#!/usr/bin/env bash
# Modular Orchestration Pipeline Helper (v4.0 - Portable, Config-Driven & Polyglot)
# Automates config loading, dynamic path resolution, workspace/worktree bootstrap,
# polyglot inventory, frontmatter-friendly handoff checks, and scoped check runs.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
CONFIG_FILE="${ORCHESTRATION_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/orchestration/config.json}"
OS_NAME="$(uname -s 2>/dev/null || echo Linux)"

expand_tilde() {
  local p="${1:-}"
  if [[ "$p" == "~" ]]; then
    printf "%s" "$HOME"
  elif [[ "$p" == "~/"* ]]; then
    printf "%s/%s" "$HOME" "${p#~/}"
  else
    printf "%s" "$p"
  fi
}

# Portable JSON query helper using node -> python3 -> jq fallback.
# Passes CONFIG_FILE as argv[1] and an expression/mode as argv[2..].
run_json_helper() {
  local mode="$1"
  shift
  if command -v node >/dev/null 2>&1; then
    node - "$CONFIG_FILE" "$mode" "$@" <<'NODE_EOF'
const fs = require("fs");
const os = require("os");
const path = require("path");

const cfgPath = process.argv[2];
const mode = process.argv[3];
const args = process.argv.slice(4);

const expand = (p) => {
  if (typeof p !== "string") return "";
  if (p === "~") return os.homedir();
  if (p.startsWith("~/")) return path.join(os.homedir(), p.slice(2));
  return p;
};

let cfg = null;
let exists = false;
if (fs.existsSync(cfgPath)) {
  exists = true;
  try {
    cfg = JSON.parse(fs.readFileSync(cfgPath, "utf8"));
  } catch (err) {
    process.stderr.write(`[ERROR] Invalid JSON in ${cfgPath}: ${err.message}\n`);
    process.exit(2);
  }
}

const getPath = (obj, dotPath, fallback = "") => {
  if (!obj) return fallback;
  let cur = obj;
  for (const part of dotPath.split(".")) {
    if (cur && Object.prototype.hasOwnProperty.call(cur, part) && cur[part] !== undefined && cur[part] !== null) {
      cur = cur[part];
    } else {
      return fallback;
    }
  }
  return cur;
};

if (mode === "exists") {
  process.stdout.write(exists ? "1" : "0");
  process.exit(0);
}

if (mode === "get") {
  const val = getPath(cfg, args[0], args[1] ?? "");
  if (typeof val === "boolean") process.stdout.write(val ? "true" : "false");
  else if (typeof val === "object") process.stdout.write(JSON.stringify(val));
  else process.stdout.write(String(val));
  process.exit(0);
}

if (mode === "role-chain") {
  const roleName = args[0];
  const roleObj = getPath(cfg, `roles.${roleName}`, null) || getPath(cfg, `custom_roles.${roleName}`, null);
  const profiles = getPath(cfg, "profiles", {});
  const names = [];
  if (roleObj && roleObj.profile) names.push(roleObj.profile);
  if (roleObj && Array.isArray(roleObj.fallback)) {
    for (const f of roleObj.fallback) names.push(f);
  }
  const seen = new Set();
  for (const pname of names) {
    if (!pname || seen.has(pname)) continue;
    seen.add(pname);
    const prof = profiles[pname];
    if (prof && prof.agent) {
      process.stdout.write(`${pname}|${prof.agent}|${prof.args || ""}\n`);
    }
  }
  process.exit(0);
}

if (mode === "capability") {
  const capName = args[0];
  const raw = getPath(cfg, `capabilities.${capName}`, "");
  const resolved = expand(raw);
  if (resolved && fs.existsSync(resolved)) {
    process.stdout.write(resolved);
    process.exit(0);
  }
  const roots = getPath(cfg, "skill_search_roots", [
    "~/.gemini/config/skills",
    "~/.agents/skills",
    "~/.claude/skills",
    "~/.codex/skills",
  ]);
  const candidates = {
    setup: ["setup", "orchestration-setup"],
    adr: ["adr"],
    ui_web: ["ui-verify", "webapp-testing"],
    ui_mobile: ["rn-testing", "mobile-verify"],
    ship: ["ship"],
    code_review: ["pr-review", "code-review-and-quality"],
    e2e_web: ["playwright-best-practices", "webapp-testing"],
  }[capName] || [capName];
  for (const r of roots) {
    const base = expand(r);
    for (const c of candidates) {
      const cand = path.join(base, c, "SKILL.md");
      if (fs.existsSync(cand)) {
        process.stdout.write(cand);
        process.exit(0);
      }
    }
  }
  process.exit(1);
}

if (mode === "dump-flat") {
  const out = {};
  out.CONFIG_MISSING = exists ? "0" : "1";
  out.HARNESS_NAME = String(getPath(cfg, "harness.name", "generic"));
  out.WAKEUP_MODE = String(getPath(cfg, "harness.wakeup_mode", "reactive"));
  out.POLL_INTERVAL_SEC = String(getPath(cfg, "harness.poll_interval_sec", 15));
  out.HARNESS_ADAPTER = String(getPath(cfg, "harness.adapter", out.HARNESS_NAME === "antigravity" ? "antigravity" : "generic"));
  out.RUNTIME_BACKEND = String(getPath(cfg, "runtime.backend", "orca"));
  out.RUNTIME_CLI_CMD = String(getPath(cfg, "runtime.cli_command", "auto"));
  out.PIPELINE_ROOT_SPEC = String(getPath(cfg, "pipeline.root", ".pipeline"));
  out.DEFAULT_SDD_MODE = String(getPath(cfg, "workflow.default_sdd_mode", "FULL_SDD"));
  out.MAX_FIX_ROUNDS = String(getPath(cfg, "workflow.max_fix_rounds", 2));
  out.GATE_1_DEFAULT = String(getPath(cfg, "workflow.gates.gate1", "require_approval"));
  out.GATE_2_DEFAULT = String(getPath(cfg, "workflow.gates.gate2", "require_approval"));
  out.ALLOW_COORDINATOR_HOTFIX = getPath(cfg, "workflow.allow_coordinator_hotfix", false) ? "true" : "false";
  out.STRICT_EVIDENCE = getPath(cfg, "workflow.strict_evidence", true) ? "true" : "false";
  out.PR_PROVIDER = String(getPath(cfg, "git.pr_provider", "auto"));
  out.AUTO_COMMIT = getPath(cfg, "git.auto_commit", true) ? "true" : "false";
  out.COMMIT_STYLE = String(getPath(cfg, "git.commit_style", "conventional"));

  const profiles = getPath(cfg, "profiles", {});
  const roleMap = {
    WORKER: "worker",
    FAST_WORKER: "fast_worker",
    CODER: "coder",
    SDD_CODER: "sdd_coder",
    TESTER_RED: "tester_red",
    TESTER: "tester",
    REVIEWER: "reviewer",
  };
  for (const [envPrefix, roleKey] of Object.entries(roleMap)) {
    const r = getPath(cfg, `roles.${roleKey}`, null);
    const prof = r && r.profile ? profiles[r.profile] : null;
    out[`${envPrefix}_AGENT`] = prof && prof.agent ? String(prof.agent) : "";
    out[`${envPrefix}_MODEL_ARGS`] = prof && prof.args ? String(prof.args) : "";
    const fb = r && Array.isArray(r.fallback) ? r.fallback : [];
    out[`${envPrefix}_FALLBACK`] = fb.join(",");
  }

  const caps = getPath(cfg, "capabilities", {});
  for (const k of ["setup", "adr", "ui_web", "ui_mobile", "ship", "code_review", "e2e_web"]) {
    const p = expand(caps[k] || "");
    out[`CAP_${k.toUpperCase()}`] = p && fs.existsSync(p) ? p : "";
  }

  const overlays = getPath(cfg, "policy_overlays", []);
  out.POLICY_OVERLAYS = Array.isArray(overlays)
    ? overlays.map(expand).filter((p) => p && fs.existsSync(p)).join(",")
    : "";

  for (const [k, v] of Object.entries(out)) {
    process.stdout.write(`${k}\t${v}\n`);
  }
  process.exit(0);
}

if (mode === "repo-override") {
  const repoRoot = args[0];
  const key = args[1];
  const overrides = getPath(cfg, "repo_overrides", {});
  if (overrides && overrides[repoRoot] && overrides[repoRoot][key] !== undefined) {
    const val = overrides[repoRoot][key];
    process.stdout.write(typeof val === "boolean" ? (val ? "true" : "false") : String(val));
  }
  process.exit(0);
}

if (mode === "doctor-data") {
  const profiles = getPath(cfg, "profiles", {});
  for (const [pname, p] of Object.entries(profiles)) {
    process.stdout.write(`PROFILE\t${pname}\t${p.agent || ""}\n`);
  }
  const caps = getPath(cfg, "capabilities", {});
  for (const [cname, cpath] of Object.entries(caps)) {
    if (cpath) {
      process.stdout.write(`CAP\t${cname}\t${expand(cpath)}\n`);
    }
  }
  process.exit(0);
}
NODE_EOF
  elif command -v python3 >/dev/null 2>&1; then
    python3 - "$CONFIG_FILE" "$mode" "$@" <<'PY_EOF'
import json, os, sys

cfg_path = sys.argv[1]
mode = sys.argv[2]
args = sys.argv[3:]

def expand(p):
    return os.path.expanduser(p) if isinstance(p, str) and p else ""

cfg = None
exists = os.path.isfile(cfg_path)
if exists:
    try:
        with open(cfg_path, "r", encoding="utf-8") as f:
            cfg = json.load(f)
    except Exception as e:
        sys.stderr.write(f"[ERROR] Invalid JSON in {cfg_path}: {e}\n")
        sys.exit(2)

def get_path(obj, dot, default=""):
    if not isinstance(obj, dict):
        return default
    cur = obj
    for part in dot.split("."):
        if isinstance(cur, dict) and part in cur and cur[part] is not None:
            cur = cur[part]
        else:
            return default
    return cur

if mode == "exists":
    sys.stdout.write("1" if exists else "0")
elif mode == "get":
    val = get_path(cfg, args[0], args[1] if len(args) > 1 else "")
    if isinstance(val, bool):
        sys.stdout.write("true" if val else "false")
    elif isinstance(val, (dict, list)):
        sys.stdout.write(json.dumps(val))
    else:
        sys.stdout.write(str(val))
elif mode == "role-chain":
    role_name = args[0]
    role_obj = get_path(cfg, f"roles.{role_name}", None) or get_path(cfg, f"custom_roles.{role_name}", None)
    profiles = get_path(cfg, "profiles", {})
    names = []
    if isinstance(role_obj, dict):
        if role_obj.get("profile"):
            names.append(role_obj["profile"])
        for fb in role_obj.get("fallback", []) or []:
            names.append(fb)
    seen = set()
    for pname in names:
        if not pname or pname in seen:
            continue
        seen.add(pname)
        prof = profiles.get(pname) if isinstance(profiles, dict) else None
        if isinstance(prof, dict) and prof.get("agent"):
            sys.stdout.write(f"{pname}|{prof['agent']}|{prof.get('args', '')}\n")
elif mode == "capability":
    cap_name = args[0]
    raw = get_path(cfg, f"capabilities.{cap_name}", "")
    resolved = expand(raw)
    if resolved and os.path.isfile(resolved):
        sys.stdout.write(resolved)
        sys.exit(0)
    roots = get_path(cfg, "skill_search_roots", [
        "~/.gemini/config/skills", "~/.agents/skills", "~/.claude/skills", "~/.codex/skills"
    ])
    cands = {
        "setup": ["setup", "orchestration-setup"],
        "adr": ["adr"],
        "ui_web": ["ui-verify", "webapp-testing"],
        "ui_mobile": ["rn-testing", "mobile-verify"],
        "ship": ["ship"],
        "code_review": ["pr-review", "code-review-and-quality"],
        "e2e_web": ["playwright-best-practices", "webapp-testing"],
    }.get(cap_name, [cap_name])
    for r in roots:
        base = expand(r)
        for c in cands:
            cand = os.path.join(base, c, "SKILL.md")
            if os.path.isfile(cand):
                sys.stdout.write(cand)
                sys.exit(0)
    sys.exit(1)
elif mode == "dump-flat":
    harness_name = str(get_path(cfg, "harness.name", "generic"))
    out = {
        "CONFIG_MISSING": "0" if exists else "1",
        "HARNESS_NAME": harness_name,
        "WAKEUP_MODE": str(get_path(cfg, "harness.wakeup_mode", "reactive")),
        "POLL_INTERVAL_SEC": str(get_path(cfg, "harness.poll_interval_sec", 15)),
        "HARNESS_ADAPTER": str(get_path(cfg, "harness.adapter", "antigravity" if harness_name == "antigravity" else "generic")),
        "RUNTIME_BACKEND": str(get_path(cfg, "runtime.backend", "orca")),
        "RUNTIME_CLI_CMD": str(get_path(cfg, "runtime.cli_command", "auto")),
        "PIPELINE_ROOT_SPEC": str(get_path(cfg, "pipeline.root", ".pipeline")),
        "DEFAULT_SDD_MODE": str(get_path(cfg, "workflow.default_sdd_mode", "FULL_SDD")),
        "MAX_FIX_ROUNDS": str(get_path(cfg, "workflow.max_fix_rounds", 2)),
        "GATE_1_DEFAULT": str(get_path(cfg, "workflow.gates.gate1", "require_approval")),
        "GATE_2_DEFAULT": str(get_path(cfg, "workflow.gates.gate2", "require_approval")),
        "ALLOW_COORDINATOR_HOTFIX": "true" if get_path(cfg, "workflow.allow_coordinator_hotfix", False) else "false",
        "STRICT_EVIDENCE": "true" if get_path(cfg, "workflow.strict_evidence", True) else "false",
        "PR_PROVIDER": str(get_path(cfg, "git.pr_provider", "auto")),
        "AUTO_COMMIT": "true" if get_path(cfg, "git.auto_commit", True) else "false",
        "COMMIT_STYLE": str(get_path(cfg, "git.commit_style", "conventional")),
    }
    profiles = get_path(cfg, "profiles", {})
    role_map = {
        "WORKER": "worker", "FAST_WORKER": "fast_worker", "CODER": "coder",
        "SDD_CODER": "sdd_coder", "TESTER_RED": "tester_red", "TESTER": "tester", "REVIEWER": "reviewer"
    }
    for prefix, rkey in role_map.items():
        r = get_path(cfg, f"roles.{rkey}", {})
        prof = profiles.get(r.get("profile", ""), {}) if isinstance(r, dict) and isinstance(profiles, dict) else {}
        out[f"{prefix}_AGENT"] = str(prof.get("agent", "")) if isinstance(prof, dict) else ""
        out[f"{prefix}_MODEL_ARGS"] = str(prof.get("args", "")) if isinstance(prof, dict) else ""
        fb = r.get("fallback", []) if isinstance(r, dict) else []
        out[f"{prefix}_FALLBACK"] = ",".join(fb) if isinstance(fb, list) else ""
    caps = get_path(cfg, "capabilities", {})
    for k in ["setup", "adr", "ui_web", "ui_mobile", "ship", "code_review", "e2e_web"]:
        p = expand(caps.get(k, "") if isinstance(caps, dict) else "")
        out[f"CAP_{k.upper()}"] = p if (p and os.path.isfile(p)) else ""
    overlays = get_path(cfg, "policy_overlays", [])
    out["POLICY_OVERLAYS"] = ",".join(
        p for p in (expand(x) for x in (overlays if isinstance(overlays, list) else []))
        if p and os.path.isfile(p)
    )
    for k, v in out.items():
        sys.stdout.write(f"{k}\t{v}\n")
elif mode == "repo-override":
    overrides = get_path(cfg, "repo_overrides", {})
    if isinstance(overrides, dict) and args[0] in overrides and args[1] in overrides[args[0]]:
        val = overrides[args[0]][args[1]]
        sys.stdout.write(("true" if val else "false") if isinstance(val, bool) else str(val))
elif mode == "doctor-data":
    profiles = get_path(cfg, "profiles", {})
    if isinstance(profiles, dict):
        for pname, p in profiles.items():
            if isinstance(p, dict):
                sys.stdout.write(f"PROFILE\t{pname}\t{p.get('agent', '')}\n")
    caps = get_path(cfg, "capabilities", {})
    if isinstance(caps, dict):
        for cname, cpath in caps.items():
            if cpath:
                sys.stdout.write(f"CAP\t{cname}\t{expand(cpath)}\n")
PY_EOF
  else
    echo "[HALT] Neither node nor python3 is installed to parse ${CONFIG_FILE}." >&2
    return 1
  fi
}

# Safely detect Orca CLI binary (avoiding Linux GNOME 'orca' screen reader).
resolve_orca_bin() {
  local configured="${1:-auto}"
  if [[ -n "${ORCA_CLI_COMMAND:-}" ]]; then
    printf "%s" "$ORCA_CLI_COMMAND"
    return 0
  fi
  if [[ -n "$configured" && "$configured" != "auto" ]]; then
    printf "%s" "$(expand_tilde "$configured")"
    return 0
  fi
  if command -v orca-ide >/dev/null 2>&1; then
    printf "orca-ide"
    return 0
  fi
  if command -v orca >/dev/null 2>&1; then
    local orca_path
    orca_path="$(command -v orca)"
    # On Linux, /usr/bin/orca is often the GNOME screen reader; verify it supports orchestration.
    if [[ "$OS_NAME" == "Linux" && "$orca_path" == "/usr/bin/orca" ]]; then
      if [[ -x "${HOME}/.config/orca/linux-orca-cli-shim/orca" ]]; then
        printf "%s" "${HOME}/.config/orca/linux-orca-cli-shim/orca"
        return 0
      fi
      printf "orca-ide"
      return 0
    fi
    if "$orca_path" orchestration --help >/dev/null 2>&1; then
      printf "orca"
      return 0
    fi
  fi
  if [[ "$OS_NAME" == "Linux" && -x "${HOME}/.config/orca/linux-orca-cli-shim/orca" ]]; then
    printf "%s" "${HOME}/.config/orca/linux-orca-cli-shim/orca"
    return 0
  fi
  printf "orca-ide"
}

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

# Compute pipeline base directory (inside MAIN_ROOT when relative, or external per-repo cache when absolute).
resolve_pipeline_base() {
  local main_root="$1"
  local root_spec
  root_spec="${ORCHESTRATION_PIPELINE_ROOT:-$(run_json_helper get pipeline.root ".pipeline" 2>/dev/null || echo ".pipeline")}"
  root_spec="$(expand_tilde "$root_spec")"
  if [[ "$root_spec" == /* ]]; then
    local repo_base repo_hash
    repo_base="$(basename "$main_root" | tr -cs 'a-zA-Z0-9._-' '-')"
    if command -v sha256sum >/dev/null 2>&1; then
      repo_hash="$(printf "%s" "$main_root" | sha256sum | cut -c1-8)"
    elif command -v shasum >/dev/null 2>&1; then
      repo_hash="$(printf "%s" "$main_root" | shasum -a 256 | cut -c1-8)"
    else
      repo_hash="$(printf "%s" "$main_root" | cksum | awk '{print $1}')"
    fi
    printf "%s/%s-%s" "${root_spec%/}" "$repo_base" "$repo_hash"
  else
    printf "%s/%s" "$main_root" "${root_spec%/}"
  fi
}

# Add untracked helper patterns to .git/info/exclude WITHOUT hiding files tracked by Git.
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

  local root_spec
  root_spec="${ORCHESTRATION_PIPELINE_ROOT:-$(run_json_helper get pipeline.root ".pipeline" 2>/dev/null || echo ".pipeline")}"
  local -a patterns=()
  if [[ "$root_spec" != /* && "$root_spec" != "~"* ]]; then
    patterns+=("${root_spec%/}/")
  fi
  patterns+=("node_modules" ".venv" "venv" ".env" ".env.*" "!.env.example" "!.env.sample" "!.env.template")

  # Only exclude local agent folders / lockfiles if not already tracked by the repo.
  local optional_pat probe
  for optional_pat in ".agents/" ".agent/" "skills-lock.json"; do
    probe="${optional_pat%/}"
    if ! git ls-files --error-unmatch "$probe" >/dev/null 2>&1; then
      patterns+=("$optional_pat")
    fi
  done

  local pat
  for pat in "${patterns[@]}"; do
    if ! grep -qxF "$pat" "$exclude_file" 2>/dev/null; then
      printf "%s\n" "$pat" >> "$exclude_file"
    fi
  done
}

# OS-aware fast directory copy (Linux CoW reflink, macOS APFS clone, POSIX fallback).
copy_tree() {
  local src="$1"
  local dst="$2"
  mkdir -p "$(dirname "$dst")"
  if [[ -L "$dst" ]]; then
    rm -f "$dst" 2>/dev/null || true
  fi
  if [[ "$OS_NAME" == "Darwin" ]]; then
    cp -cRp "$src" "$dst" 2>/dev/null && return 0
  else
    cp --reflink=auto -a "$src" "$dst" 2>/dev/null && return 0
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
    if [[ "$OS_NAME" == "Darwin" ]]; then
      cp -cRn "${src}/." "${dst}/" 2>/dev/null && return 0
    else
      cp --reflink=auto -an "${src}/." "${dst}/" 2>/dev/null && return 0
    fi
    cp -Rn "${src}/." "${dst}/" 2>/dev/null || true
  fi
}

# Safely bootstrap untracked .env* files, node_modules, and local skill dirs into a child worktree.
# Avoids copying Python .venv (which breaks hardcoded shebangs); uses uv sync when available or invokes MAIN_ROOT/.venv directly.
bootstrap_worktree() {
  local main_root="$1"
  local wt_root="$2"
  ensure_git_excludes

  if [[ "$main_root" == "$wt_root" ]]; then
    return 0
  fi

  local custom_setup
  custom_setup="$(run_json_helper repo-override "$main_root" worktree_setup_cmd 2>/dev/null || true)"
  if [[ -n "$custom_setup" ]]; then
    (cd "$wt_root" && bash -c "$custom_setup") || true
  fi

  # 1. Copy untracked .env* files and skills-lock.json (up to depth 4) if missing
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
  done < <(find "$main_root" -maxdepth 4 \
    \( -name ".git" -o -name "node_modules" -o -name ".venv" -o -name "venv" -o -name ".agents" -o -name ".agent" -o -name ".pipeline" -o -name ".worktrees" -o -name ".next" -o -name ".nuxt" -o -name "dist" -o -name "build" -o -name "out" -o -name "target" -o -name "bin" -o -name "obj" -o -name "vendor" \) -prune \
    -o -type f \( -name ".env" -o -name ".env.*" -o -name "skills-lock.json" \) -print 2>/dev/null)

  # 2. Bootstrap node_modules (copy/reinstall, never symlink so bundlers resolve inside worktree)
  if [[ "${ORCA_ORCH_BOOTSTRAP_DEPS:-1}" != "0" ]]; then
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
  done < <(find "$main_root" -maxdepth 4 \
    \( -name ".git" -o -name ".venv" -o -name "venv" -o -name ".agents" -o -name ".agent" -o -name ".pipeline" -o -name ".worktrees" -o -name ".next" -o -name ".nuxt" -o -name "dist" -o -name "build" -o -name "out" -o -name "target" -o -name "bin" -o -name "obj" -o -name "vendor" \) -prune \
    -o -type d -name "node_modules" -print -prune 2>/dev/null)

  # 3. Python uv sync (when uv.lock exists and .venv missing in child worktree); avoids copying broken shebangs
  if command -v uv >/dev/null 2>&1; then
    while IFS= read -r uvlock; do
      [[ -n "$uvlock" ]] || continue
      local py_dir
      py_dir="$(dirname "$uvlock")"
      if [[ ! -d "${py_dir}/.venv" ]]; then
        (cd "$py_dir" && uv sync --offline --frozen >/dev/null 2>&1 || true)
      fi
    done < <(find "$wt_root" -maxdepth 4 \
      \( -name ".git" -o -name "node_modules" -o -name ".venv" -o -name "venv" -o -name ".pipeline" -o -name ".worktrees" \) -prune \
      -o -type f -name "uv.lock" -print 2>/dev/null)
  fi
  fi

  # 4. Merge local untracked skill directories (.agents/.agent/.claude/.codex) without clobbering tracked files
  while IFS= read -r agent_path; do
    [[ -n "$agent_path" ]] || continue
    local rel="${agent_path#"${main_root}/"}"
    local target="${wt_root}/${rel}"
    if [[ -d "$(dirname "$target")" ]]; then
      merge_copy_dir "$agent_path" "$target"
    fi
  done < <(find "$main_root" -maxdepth 4 \
    \( -name ".git" -o -name "node_modules" -o -name ".venv" -o -name "venv" -o -name ".pipeline" -o -name ".worktrees" -o -name ".next" -o -name "dist" -o -name "build" -o -name "target" \) -prune \
    -o -type d \( -name ".agents" -o -name ".agent" \) -print -prune 2>/dev/null)
}

resolve_slug() {
  local pbase="$1"
  local slug="${2:-}"
  if [[ -n "$slug" ]]; then
    printf "%s" "$slug"
    return 0
  fi

  local branch cand=""
  branch="$(git rev-parse --abbrev-ref HEAD 2>/dev/null || true)"
  if [[ "$branch" =~ ^(feat|feature|fix|bugfix|hotfix|chore|refactor|fanout|task|docs|ci|test)[/-](.+)$ ]]; then
    cand="${BASH_REMATCH[2]}"
  elif [[ "$branch" =~ ^[A-Z]+-[0-9]+-(.+)$ ]]; then
    cand="${BASH_REMATCH[1]}"
  fi

  if [[ -n "$cand" && -d "${pbase}/${cand}" ]]; then
    printf "%s" "$cand"
    return 0
  fi

  if [[ -d "$pbase" ]]; then
    local dname
    while IFS= read -r dname; do
      [[ -n "$dname" ]] || continue
      if [[ -n "$branch" && "$branch" == *"$dname"* ]]; then
        printf "%s" "$dname"
        return 0
      fi
    done < <(ls -1t "$pbase" 2>/dev/null || true)

    if [[ -n "$cand" ]]; then
      printf "%s" "$cand"
      return 0
    fi
    ls -1t "$pbase" 2>/dev/null | head -n 1 || true
  elif [[ -n "$cand" ]]; then
    printf "%s" "$cand"
  fi
}

# Detect default base branch cleanly via origin/HEAD before falling back to main/master/dev.
detect_base_branch() {
  local repo_root="$1"
  local override
  override="$(run_json_helper repo-override "$repo_root" base_branch 2>/dev/null || true)"
  if [[ -n "$override" ]]; then
    printf "%s" "$override"
    return 0
  fi
  local origin_head
  origin_head="$(git -C "$repo_root" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null || true)"
  if [[ -n "$origin_head" ]]; then
    printf "%s" "${origin_head#origin/}"
    return 0
  fi
  local ref
  for ref in main master dev develop; do
    if git -C "$repo_root" rev-parse --verify "$ref" >/dev/null 2>&1; then
      printf "%s" "$ref"
      return 0
    fi
  done
  printf "main"
}

detect_pr_provider() {
  local repo_root="$1"
  local configured
  configured="$(run_json_helper get git.pr_provider "auto" 2>/dev/null || echo "auto")"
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

run_one() {
  local label="$1"
  local cmd_str="$2"
  local safe_label="${label//[^a-zA-Z0-9._-]/_}"
  local log_dir="${PIPELINE_DIR:+${PIPELINE_DIR}/logs}"
  local logfile
  if [[ -n "$log_dir" ]]; then
    mkdir -p "$log_dir"
    logfile="${log_dir}/check-${safe_label}-$$.log"
  else
    local tmp_base="${TMPDIR:-/tmp}"
    logfile="${tmp_base%/}/orca-check-${safe_label}-$$.log"
  fi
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

# Resolve matching npm script name with common aliases (e.g. typecheck -> type-check | check-types | tsc).
resolve_pkg_script() {
  local pkg="$1"
  local kind="$2"
  local -a candidates=()
  case "$kind" in
    test) candidates=("test" "test:unit" "test:ci") ;;
    typecheck) candidates=("typecheck" "type-check" "check-types" "tsc" "types") ;;
    lint) candidates=("lint" "lint:check" "check") ;;
    build) candidates=("build") ;;
    *) candidates=("$kind") ;;
  esac

  local cand
  for cand in "${candidates[@]}"; do
    if command -v node >/dev/null 2>&1; then
      if node -e '
        const fs = require("fs");
        const p = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
        const s = p.scripts && p.scripts[process.argv[2]];
        if (!s || /no test specified/i.test(s)) process.exit(1);
      ' "$pkg" "$cand" 2>/dev/null; then
        printf "%s" "$cand"
        return 0
      fi
    elif command -v python3 >/dev/null 2>&1; then
      if python3 -c '
import json, sys
d = json.load(open(sys.argv[1]))
s = (d.get("scripts") or {}).get(sys.argv[2], "")
sys.exit(0 if s and "no test specified" not in s.lower() else 1)
' "$pkg" "$cand" 2>/dev/null; then
        printf "%s" "$cand"
        return 0
      fi
    elif grep -qE "\"${cand}\"[[:space:]]*:" "$pkg" 2>/dev/null; then
      printf "%s" "$cand"
      return 0
    fi
  done
  return 1
}

find_verify_skills() {
  local root="$1"
  find "$root" -maxdepth 5 \
    \( -name ".git" -o -name "node_modules" -o -name ".venv" -o -name "venv" -o -name ".pipeline" -o -name ".worktrees" -o -name ".next" -o -name "dist" -o -name "build" -o -name "target" -o -name "bin" -o -name "obj" -o -name "vendor" \) -prune \
    -o -type f -name "SKILL.md" \( -path "*/.agents/skills/verify-*/SKILL.md" -o -path "*/.agent/skills/verify-*/SKILL.md" -o -path "*/.claude/skills/verify-*/SKILL.md" -o -path "*/.codex/skills/verify-*/SKILL.md" \) -print 2>/dev/null | sort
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

is_subproject_dir() {
  local d="$1"
  [[ -f "${d}/package.json" || -f "${d}/pyproject.toml" || -f "${d}/pytest.ini" || -f "${d}/setup.py" || \
     -f "${d}/go.mod" || -f "${d}/Cargo.toml" || -f "${d}/pom.xml" || -f "${d}/build.gradle" || \
     -f "${d}/build.gradle.kts" || -f "${d}/Gemfile" || -f "${d}/composer.json" || \
     -f "${d}/pubspec.yaml" || -f "${d}/Package.swift" || -f "${d}/mix.exs" ]] && return 0
  compgen -G "${d}/*.sln" >/dev/null 2>&1 && return 0
  compgen -G "${d}/*.slnx" >/dev/null 2>&1 && return 0
  compgen -G "${d}/*.csproj" >/dev/null 2>&1 && return 0
  return 1
}

find_subproject_root() {
  local start_path="$1"
  local stop_root="$2"
  local cur="$start_path"
  [[ -f "$cur" ]] && cur="$(dirname "$cur")"
  while [[ -n "$cur" && "$cur" == "${stop_root}"* ]]; do
    if is_subproject_dir "$cur"; then
      printf "%s" "$cur"
      return 0
    fi
    [[ "$cur" == "$stop_root" ]] && break
    cur="$(dirname "$cur")"
  done
  return 0
}

find_manifests() {
  local root="$1"
  local depth="${2:-4}"
  find "$root" -maxdepth "$depth" \
    \( -name ".git" -o -name "node_modules" -o -name ".venv" -o -name "venv" -o -name ".pipeline" -o -name ".worktrees" -o -name ".next" -o -name ".nuxt" -o -name ".svelte-kit" -o -name "dist" -o -name "build" -o -name "out" -o -name "target" -o -name "bin" -o -name "obj" -o -name "vendor" -o -name ".gradle" -o -name "__pycache__" -o -name ".dart_tool" \) -prune \
    -o -type f \( -name "package.json" -o -name "pyproject.toml" -o -name "pytest.ini" -o -name "go.mod" -o -name "Cargo.toml" -o -name "*.sln" -o -name "*.slnx" -o -name "*.csproj" -o -name "pom.xml" -o -name "build.gradle" -o -name "build.gradle.kts" -o -name "Gemfile" -o -name "composer.json" -o -name "pubspec.yaml" -o -name "Package.swift" -o -name "mix.exs" \) -print 2>/dev/null | sort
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
    if is_subproject_dir "$abs_dir"; then
      add_unique "$abs_dir"
    else
      local mdir
      while IFS= read -r mdir; do
        add_unique "$(dirname "$mdir")"
      done < <(find_manifests "$abs_dir" 3)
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
      local default_base base_ref="" ref
      default_base="$(detect_base_branch "$wt_root")"
      for ref in "origin/${default_base}" "$default_base" origin/main main master origin/dev dev; do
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

  # 2. Fallback to manifests across repo if nothing matched
  if [[ ${#found[@]} -eq 0 ]]; then
    local mfile
    while IFS= read -r mfile; do
      add_unique "$(dirname "$mfile")"
    done < <(find_manifests "$wt_root" 3)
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
    local pm kind resolved_script
    pm="$(detect_pkg_mgr "$dir" "$wt_root")"
    for kind in test typecheck lint build; do
      if [[ "$check_type" == "all" || "$check_type" == "$kind" ]]; then
        if resolved_script="$(resolve_pkg_script "${dir}/package.json" "$kind")"; then
          ran=$((ran + 1))
          run_one "${name}:${resolved_script}" "cd \"${dir}\" && ${pm} run ${resolved_script}" || rc=1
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

  # C# / .NET
  if compgen -G "${dir}/*.sln" >/dev/null 2>&1 || compgen -G "${dir}/*.slnx" >/dev/null 2>&1 || compgen -G "${dir}/*.csproj" >/dev/null 2>&1; then
    if command -v dotnet >/dev/null 2>&1; then
      if [[ "$check_type" == "all" || "$check_type" == "build" || "$check_type" == "typecheck" ]]; then
        ran=$((ran + 1))
        run_one "${name}:dotnet-build" "cd \"${dir}\" && dotnet build --nologo" || rc=1
      fi
      if [[ "$check_type" == "all" || "$check_type" == "test" ]]; then
        ran=$((ran + 1))
        run_one "${name}:dotnet-test" "cd \"${dir}\" && dotnet test --nologo" || rc=1
      fi
    fi
  fi

  # Java / Kotlin (Gradle or Maven)
  if [[ -f "${dir}/build.gradle" || -f "${dir}/build.gradle.kts" ]]; then
    local gradle_bin="gradle"
    [[ -x "${dir}/gradlew" ]] && gradle_bin="./gradlew"
    if [[ "$check_type" == "all" || "$check_type" == "test" ]]; then
      ran=$((ran + 1))
      run_one "${name}:gradle-test" "cd \"${dir}\" && ${gradle_bin} test" || rc=1
    fi
    if [[ "$check_type" == "all" || "$check_type" == "build" ]]; then
      ran=$((ran + 1))
      run_one "${name}:gradle-build" "cd \"${dir}\" && ${gradle_bin} assemble" || rc=1
    fi
  elif [[ -f "${dir}/pom.xml" ]] && command -v mvn >/dev/null 2>&1; then
    if [[ "$check_type" == "all" || "$check_type" == "test" ]]; then
      ran=$((ran + 1))
      run_one "${name}:mvn-test" "cd \"${dir}\" && mvn -q test" || rc=1
    fi
    if [[ "$check_type" == "all" || "$check_type" == "build" ]]; then
      ran=$((ran + 1))
      run_one "${name}:mvn-compile" "cd \"${dir}\" && mvn -q test-compile" || rc=1
    fi
  fi

  # Ruby
  if [[ -f "${dir}/Gemfile" ]] && command -v bundle >/dev/null 2>&1; then
    if [[ "$check_type" == "all" || "$check_type" == "test" ]]; then
      ran=$((ran + 1))
      if [[ -d "${dir}/spec" ]]; then
        run_one "${name}:rspec" "cd \"${dir}\" && bundle exec rspec" || rc=1
      else
        run_one "${name}:rake-test" "cd \"${dir}\" && bundle exec rake test" || rc=1
      fi
    fi
  fi

  # PHP
  if [[ -f "${dir}/composer.json" ]]; then
    if [[ "$check_type" == "all" || "$check_type" == "test" ]]; then
      if [[ -x "${dir}/vendor/bin/phpunit" ]]; then
        ran=$((ran + 1))
        run_one "${name}:phpunit" "cd \"${dir}\" && ./vendor/bin/phpunit" || rc=1
      elif command -v composer >/dev/null 2>&1; then
        ran=$((ran + 1))
        run_one "${name}:composer-test" "cd \"${dir}\" && composer test" || rc=1
      fi
    fi
  fi

  # Dart / Flutter
  if [[ -f "${dir}/pubspec.yaml" ]]; then
    local dart_cmd="dart"
    grep -qE "^[[:space:]]*flutter:" "${dir}/pubspec.yaml" 2>/dev/null && command -v flutter >/dev/null 2>&1 && dart_cmd="flutter"
    if [[ "$check_type" == "all" || "$check_type" == "lint" || "$check_type" == "typecheck" ]]; then
      ran=$((ran + 1))
      run_one "${name}:${dart_cmd}-analyze" "cd \"${dir}\" && ${dart_cmd} analyze" || rc=1
    fi
    if [[ "$check_type" == "all" || "$check_type" == "test" ]]; then
      ran=$((ran + 1))
      run_one "${name}:${dart_cmd}-test" "cd \"${dir}\" && ${dart_cmd} test" || rc=1
    fi
  fi

  # Swift
  if [[ -f "${dir}/Package.swift" ]] && command -v swift >/dev/null 2>&1; then
    if [[ "$check_type" == "all" || "$check_type" == "build" ]]; then
      ran=$((ran + 1))
      run_one "${name}:swift-build" "cd \"${dir}\" && swift build" || rc=1
    fi
    if [[ "$check_type" == "all" || "$check_type" == "test" ]]; then
      ran=$((ran + 1))
      run_one "${name}:swift-test" "cd \"${dir}\" && swift test" || rc=1
    fi
  fi

  # Elixir
  if [[ -f "${dir}/mix.exs" ]] && command -v mix >/dev/null 2>&1; then
    if [[ "$check_type" == "all" || "$check_type" == "test" ]]; then
      ran=$((ran + 1))
      run_one "${name}:mix-test" "cd \"${dir}\" && mix test" || rc=1
    fi
  fi

  if (( ran == 0 )); then
    echo "[SKIP] ${name}: no matching ${check_type} command detected"
  fi
  return $rc
}

# Extract a metadata field from either YAML frontmatter (key: val) or Markdown bullets (- **KEY:** `val`).
extract_meta_field() {
  local file="$1"
  local key="$2"
  local lower_key
  lower_key="$(printf "%s" "$key" | tr '[:upper:]' '[:lower:]')"
  awk -v k="$lower_key" '
    BEGIN { in_fm = 0; fm_done = 0 }
    NR == 1 && $0 == "---" { in_fm = 1; next }
    in_fm == 1 && $0 == "---" { in_fm = 0; fm_done = 1; next }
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

# Read first logical status/verdict header from either YAML frontmatter or Line-1 markdown.
extract_handoff_status() {
  local file="$1"
  local first_line
  first_line="$(head -n 1 "$file" | tr -d '\r')"
  if [[ "$first_line" == "---" ]]; then
    local val
    val="$(extract_meta_field "$file" "status")"
    if [[ -n "$val" ]]; then
      printf "STATUS: %s" "$val"
      return 0
    fi
    val="$(extract_meta_field "$file" "verdict")"
    if [[ -n "$val" ]]; then
      printf "VERDICT: %s" "$val"
      return 0
    fi
  fi
  printf "%s" "$first_line"
}

cmd="${1:-help}"
shift || true

case "$cmd" in
  config-env)
    printf 'CONFIG_FILE=%q\n' "$CONFIG_FILE"
    printf 'SKILL_DIR=%q\n' "$SKILL_DIR"
    printf 'WORKFLOWS_DIR=%q\n' "${SKILL_DIR}/workflows"
    printf 'ROLES_DIR=%q\n' "${SKILL_DIR}/roles"
    printf 'TEMPLATES_DIR=%q\n' "${SKILL_DIR}/templates"
    printf 'ADAPTERS_DIR=%q\n' "${SKILL_DIR}/adapters"
    printf 'HELPER=%q\n' "${SCRIPT_DIR}/pipeline-helper.sh"

    runtime_cli_cfg="auto"
    adapter_name="generic"
    while IFS=$'\t' read -r k v; do
      [[ -n "$k" ]] || continue
      if [[ "$k" == "RUNTIME_CLI_CMD" ]]; then
        runtime_cli_cfg="$v"
      elif [[ "$k" == "HARNESS_ADAPTER" ]]; then
        adapter_name="$v"
      fi
      printf '%s=%q\n' "$k" "$v"
    done < <(run_json_helper dump-flat)

    orca_bin="$(resolve_orca_bin "$runtime_cli_cfg")"
    printf 'ORCA_BIN=%q\n' "$orca_bin"

    adapter_file="$(expand_tilde "$adapter_name")"
    if [[ ! -f "$adapter_file" ]]; then
      if [[ -f "${SKILL_DIR}/adapters/${adapter_name}.md" ]]; then
        adapter_file="${SKILL_DIR}/adapters/${adapter_name}.md"
      else
        adapter_file="${SKILL_DIR}/adapters/generic.md"
      fi
    fi
    printf 'HARNESS_ADAPTER_FILE=%q\n' "$adapter_file"
    ;;

  role-chain)
    role_name="${1:?Usage: pipeline-helper.sh role-chain <role>}"
    run_json_helper role-chain "$role_name"
    ;;

  capability)
    cap_name="${1:?Usage: pipeline-helper.sh capability <name>}"
    run_json_helper capability "$cap_name"
    ;;

  doctor)
    echo "=== Orchestration Framework Doctor ==="
    echo "OS: ${OS_NAME}"
    echo "SKILL_DIR: ${SKILL_DIR}"
    echo "CONFIG_FILE: ${CONFIG_FILE}"
    rc=0

    if command -v git >/dev/null 2>&1; then
      echo "[OK] git: $(git --version)"
    else
      echo "[FAIL] git not found on PATH"
      rc=1
    fi

    if [[ ! -f "$CONFIG_FILE" ]]; then
      echo "[WARN] Global config not found at ${CONFIG_FILE}. Run the standalone /setup skill to initialize it."
    elif ! run_json_helper exists >/dev/null; then
      echo "[FAIL] Config JSON is invalid."
      rc=1
    else
      echo "[OK] Config JSON parsed cleanly."
    fi

    runtime_cli_cfg="$(run_json_helper get runtime.cli_command auto 2>/dev/null || echo auto)"
    orca_bin="$(resolve_orca_bin "$runtime_cli_cfg")"
    if command -v "$orca_bin" >/dev/null 2>&1; then
      echo "[OK] Runtime CLI found: ${orca_bin} ($(command -v "$orca_bin"))"
    else
      echo "[WARN] Runtime CLI not found on PATH: ${orca_bin}"
    fi

    if [[ -f "$CONFIG_FILE" ]]; then
      while IFS=$'\t' read -r kind name val; do
        [[ -n "$kind" ]] || continue
        if [[ "$kind" == "PROFILE" ]]; then
          if [[ -n "$val" ]] && command -v "$val" >/dev/null 2>&1; then
            echo "[OK] Profile '${name}' agent '${val}' found ($(command -v "$val"))"
          else
            echo "[WARN] Profile '${name}' agent '${val}' not found on PATH"
          fi
        elif [[ "$kind" == "CAP" ]]; then
          if [[ -f "$val" ]]; then
            echo "[OK] Capability '${name}' -> ${val}"
          else
            echo "[WARN] Capability '${name}' points to missing file: ${val}"
          fi
        fi
      done < <(run_json_helper doctor-data)
    fi

    exit $rc
    ;;

  init)
    json_out=0
    slug=""
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --json) json_out=1; shift ;;
        *) slug="$1"; shift ;;
      esac
    done
    : "${slug:?Usage: pipeline-helper.sh init [--json] <feature-slug>}"
    main_root="$(resolve_main_root)"
    pbase="$(resolve_pipeline_base "$main_root")"
    pipeline_dir="${pbase}/${slug}"
    mkdir -p "${pipeline_dir}/screenshots" "${pipeline_dir}/outputs" "${pipeline_dir}/tasks" "${pipeline_dir}/logs"
    ensure_git_excludes

    if (( json_out == 1 )); then
      printf '{"MAIN_ROOT":"%s","PIPELINE_DIR":"%s","SKILL_DIR":"%s","HELPER":"%s"}\n' \
        "${main_root//\"/\\\"}" "${pipeline_dir//\"/\\\"}" "${SKILL_DIR//\"/\\\"}" "${SCRIPT_DIR//\"/\\\"}/pipeline-helper.sh"
    else
      printf 'MAIN_ROOT=%q\n' "$main_root"
      printf 'PIPELINE_DIR=%q\n' "$pipeline_dir"
      printf 'SKILL_DIR=%q\n' "$SKILL_DIR"
      printf 'HELPER=%q\n' "${SCRIPT_DIR}/pipeline-helper.sh"
    fi
    ;;

  resolve)
    json_out=0
    slug_arg=""
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --json) json_out=1; shift ;;
        *) slug_arg="$1"; shift ;;
      esac
    done
    main_root="$(resolve_main_root)"
    wt_root="$(resolve_current_root)"
    bootstrap_worktree "$main_root" "$wt_root"

    pbase="$(resolve_pipeline_base "$main_root")"
    slug="$(resolve_slug "$pbase" "$slug_arg")"
    pipeline_dir=""
    [[ -n "$slug" ]] && pipeline_dir="${pbase}/${slug}"

    if (( json_out == 1 )); then
      printf '{"MAIN_ROOT":"%s","PIPELINE_DIR":"%s","SKILL_DIR":"%s","HELPER":"%s"}\n' \
        "${main_root//\"/\\\"}" "${pipeline_dir//\"/\\\"}" "${SKILL_DIR//\"/\\\"}" "${SCRIPT_DIR//\"/\\\"}/pipeline-helper.sh"
    else
      printf 'MAIN_ROOT=%q\n' "$main_root"
      if [[ -n "$pipeline_dir" ]]; then
        printf 'PIPELINE_DIR=%q\n' "$pipeline_dir"
      fi
      printf 'SKILL_DIR=%q\n' "$SKILL_DIR"
      printf 'HELPER=%q\n' "${SCRIPT_DIR}/pipeline-helper.sh"
    fi
    ;;

  bootstrap-worktree)
    main_root="$(resolve_main_root)"
    wt_root="$(resolve_current_root)"
    bootstrap_worktree "$main_root" "$wt_root"
    echo "[OK] Bootstrapped worktree (${wt_root}) from ${main_root}"
    ;;

  inventory)
    main_root="$(resolve_main_root)"
    cd "$main_root" || exit 1
    is_git=0
    git rev-parse --is-inside-work-tree >/dev/null 2>&1 && is_git=1

    list_project_files() {
      if (( is_git == 1 )); then
        git ls-files
      else
        find "$main_root" -maxdepth 4 \
          \( -name ".git" -o -name "node_modules" -o -name ".venv" -o -name "venv" -o -name ".pipeline" -o -name ".worktrees" -o -name ".next" -o -name ".nuxt" -o -name "dist" -o -name "build" -o -name "out" -o -name "target" -o -name "bin" -o -name "obj" -o -name "vendor" \) -prune \
          -o -type f -print 2>/dev/null | sed "s|^${main_root}/||" | sort
      fi
    }

    echo "=== 0. REPO DEFAULTS ==="
    if (( is_git == 1 )); then
      echo "- BASE_BRANCH: $(detect_base_branch "$main_root")"
      echo "- PR_PROVIDER: $(detect_pr_provider "$main_root")"
    else
      echo "- VCS: Non-Git workspace"
    fi

    echo "=== 1. PROJECT RULES & ADR INDEX ==="
    list_project_files | grep -E "(^|/)(AGENTS\.md|CLAUDE\.md|CODEX\.md|GEMINI\.md|CONTRIBUTING\.md|\.cursorrules|\.github/copilot-instructions\.md|README\.md|(docs/)?(adr|architecture/decisions)/.*\.md)$" | head -n 25 || echo "(none)"

    echo "=== 2. DETECTED STACK & CAPABILITY SKILLS ==="
    manifests="$(find_manifests "$main_root" 3)"
    if [[ -n "$manifests" ]]; then
      while IFS= read -r mpath; do
        [[ -n "$mpath" ]] || continue
        rel_m="${mpath#"${main_root}"/}"
        if [[ "$rel_m" == *package.json ]] && grep -qE '"(react-native|expo)"' "$mpath" 2>/dev/null; then
          mob_skill="$(run_json_helper capability ui_mobile 2>/dev/null || true)"
          if [[ -n "$mob_skill" ]]; then
            echo "- ${rel_m}: React Native / Expo -> Attach capability ui_mobile: ${mob_skill}"
          else
            echo "- ${rel_m}: React Native / Expo"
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
        echo "- Project verification skill -> Attach in REQUIRED_SKILLS: ${vpath}"
      done <<< "$verify_skills"
    fi

    for cap in ui_web adr ship code_review; do
      cpath="$(run_json_helper capability "$cap" 2>/dev/null || true)"
      if [[ -n "$cpath" ]]; then
        echo "- Available framework capability [${cap}]: ${cpath}"
      fi
    done

    echo "=== 3. EXISTING REUSABLE UI COMPONENTS ==="
    list_project_files | grep -iE "(^|/)(components|ui|shared|views|widgets|screens|pages)/.*\.(tsx|jsx|vue|svelte|astro|cshtml|razor|dart|swift)$" | grep -vE "\.(test|spec|stories)\." | head -n 45 || echo "(none)"

    echo "=== 4. EXISTING HOOKS, SERVICES, SCHEMAS & MODULES ==="
    list_project_files | grep -iE "(^|/)(hooks|store|stores|context|utils|lib|helpers|factories|services|repositories|schemas|dto|dtos|contracts|models|domain|application|handlers)/.*\.(ts|tsx|js|jsx|py|go|rs|cs|java|kt|rb|php|dart|swift|ex)$" | grep -vE "(\.(test|spec)\.|(^|/)tests?/)" | head -n 45 || echo "(none)"
    ;;

  verify-handoff)
    slug="${1:?Usage: pipeline-helper.sh verify-handoff <slug> <spec|brief|red|coder|tester-p2|reviewer|output|anti-tamper>}"
    stage="${2:?Missing stage: spec|brief|red|coder|tester-p2|reviewer|output|anti-tamper}"
    shift 2 || true
    main_root="$(resolve_main_root)"
    pbase="$(resolve_pipeline_base "$main_root")"
    pdir="${pbase}/${slug}"

    case "$stage" in
      spec)
        [[ -s "${pdir}/spec.md" ]] || { echo "[HALT] Missing or empty ${pdir}/spec.md" >&2; exit 1; }
        if grep -qE "^- \[ \]" "${pdir}/spec.md"; then
          echo "[HALT] Unresolved OPEN QUESTIONS (- [ ]) found in ${pdir}/spec.md" >&2
          exit 2
        fi
        adr_req="$(extract_meta_field "${pdir}/spec.md" "ADR_REQUIRED" | tr '[:upper:]' '[:lower:]')"
        if [[ "$adr_req" == "true" && ! -s "${pdir}/adr-draft.md" ]]; then
          echo "[HALT] ADR_REQUIRED is true but ${pdir}/adr-draft.md is missing" >&2
          exit 1
        fi
        ui_imp="$(extract_meta_field "${pdir}/spec.md" "UI_IMPACT" | tr '[:upper:]' '[:lower:]')"
        req_skills="$(extract_meta_field "${pdir}/spec.md" "REQUIRED_SKILLS")"
        if [[ "$ui_imp" == "true" && ( -z "$req_skills" || "$req_skills" == "NONE" ) ]]; then
          echo "[WARN] UI_IMPACT is true but REQUIRED_SKILLS is NONE; attach an installed UI verification capability skill if available." >&2
        fi
        verify_skills="$(find_verify_skills "$main_root" || true)"
        if [[ -n "$verify_skills" && "$req_skills" != *"verify-"* ]]; then
          vlist="$(printf "%s" "$verify_skills" | tr '\n' ',' | sed 's/,$//; s/,/, /g')"
          echo "[WARN] Project verification skill(s) detected (${vlist}) but not listed in spec.md REQUIRED_SKILLS." >&2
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
        head_line="$(extract_handoff_status "${pdir}/red-test-baseline.md")"
        [[ "$head_line" =~ ^STATUS:[[:space:]]*(RED_VERIFIED|RED_SKIPPED) ]] || {
          echo "[HALT] Invalid status in red-test-baseline.md: '$head_line'" >&2
          exit 1
        }
        echo "[OK] $head_line"
        ;;
      coder)
        [[ -s "${pdir}/changes.md" ]] || { echo "[HALT] Missing ${pdir}/changes.md" >&2; exit 1; }
        head_line="$(extract_handoff_status "${pdir}/changes.md")"
        [[ "$head_line" =~ ^STATUS:[[:space:]]*IMPLEMENTED ]] || {
          echo "[HALT] Invalid status in changes.md: '$head_line'" >&2
          exit 1
        }
        echo "[OK] $head_line"
        ;;
      tester-p2)
        [[ -s "${pdir}/test-results.md" ]] || { echo "[HALT] Missing ${pdir}/test-results.md" >&2; exit 1; }
        head_line="$(extract_handoff_status "${pdir}/test-results.md")"
        [[ "$head_line" =~ ^STATUS:[[:space:]]*(PASS|FAIL) ]] || {
          echo "[HALT] Invalid status in test-results.md: '$head_line'" >&2
          exit 1
        }
        ui_imp="$(extract_meta_field "${pdir}/spec.md" "UI_IMPACT" 2>/dev/null | tr '[:upper:]' '[:lower:]')"
        shots_req="$(extract_meta_field "${pdir}/spec.md" "SCREENSHOTS_REQUIRED" 2>/dev/null | tr '[:upper:]' '[:lower:]')"
        repo_shots="$(run_json_helper repo-override "$main_root" screenshots_required 2>/dev/null || true)"
        [[ -n "$repo_shots" ]] && shots_req="$repo_shots"
        if [[ "$ui_imp" == "true" && "$shots_req" != "false" ]]; then
          png_count="$(find "${pdir}/screenshots" -maxdepth 1 -name '*.png' 2>/dev/null | wc -l | tr -d '[:space:]')"
          if (( png_count == 0 )); then
            echo "[HALT] UI_IMPACT is true (and SCREENSHOTS_REQUIRED != false) but no .png screenshots found in ${pdir}/screenshots/" >&2
            exit 1
          fi
        fi
        echo "[OK] $head_line"
        ;;
      reviewer)
        [[ -s "${pdir}/review.md" ]] || { echo "[HALT] Missing ${pdir}/review.md" >&2; exit 1; }
        head_line="$(extract_handoff_status "${pdir}/review.md")"
        [[ "$head_line" =~ ^VERDICT:[[:space:]]*(SHIP|NEEDS[[:space:]]+WORK|BLOCK) ]] || {
          echo "[HALT] Invalid verdict in review.md: '$head_line'" >&2
          exit 1
        }
        echo "[OK] $head_line"
        ;;
      output)
        rel_out="${1:?Usage: verify-handoff <slug> output <relative-or-abs-file>}"
        out_file="$rel_out"
        [[ "$out_file" != /* ]] && out_file="${pdir}/${rel_out}"
        [[ -s "$out_file" ]] || { echo "[HALT] Missing or empty output file: ${out_file}" >&2; exit 1; }
        head_line="$(extract_handoff_status "$out_file")"
        if [[ ! "$head_line" =~ ^(STATUS:[[:space:]]*(DONE|BLOCKED|FAILED)|VERDICT:[[:space:]]*(APPROVED|NEEDS_REVISION|REJECTED)) ]]; then
          echo "[HALT] Invalid status/verdict header in ${out_file}: '$head_line'" >&2
          exit 1
        fi
        non_empty_lines="$(grep -cve '^[[:space:]]*$' "$out_file" || true)"
        if (( non_empty_lines < 4 )); then
          echo "[HALT] Anti-Empty-Pass rejected trivial output (${non_empty_lines} lines) in ${out_file}" >&2
          exit 1
        fi
        strict_ev="$(run_json_helper get workflow.strict_evidence true 2>/dev/null || echo true)"
        if [[ "$strict_ev" == "true" && "$head_line" =~ ^(STATUS:[[:space:]]*DONE|VERDICT:[[:space:]]*APPROVED) ]]; then
          # Language-agnostic evidence check: require citations (file:line or URL), code/command output, or evidence/count keywords.
          if ! grep -qiE '(Evidence|Spot-Checks|Verification|Citations|Inspected|Counts|https?://|:[0-9]+|```|exit [0-9])' "$out_file"; then
            echo "[HALT] Anti-Empty-Pass rejected ${out_file}: missing verifiable evidence, citations, or check counts" >&2
            exit 1
          fi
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
              end_ref="$2"; explicit_scope=1; shift 2 ;;
            --to=*)
              end_ref="${1#--to=}"; explicit_scope=1; shift ;;
            --allow-commit)
              [[ $# -ge 2 ]] || { echo "[HALT] Missing SHA after --allow-commit" >&2; exit 1; }
              explicit_allow_commits+=("$2"); explicit_scope=1; shift 2 ;;
            --allow-commit=*)
              explicit_allow_commits+=("${1#--allow-commit=}"); explicit_scope=1; shift ;;
            --) shift; break ;;
            -*) echo "[HALT] Unknown option for anti-tamper: $1" >&2; exit 1 ;;
            *) break ;;
          esac
        done
        (( $# > 0 )) || {
          echo "[HALT] Usage: verify-handoff <slug> anti-tamper <red-commit> [--to <end-ref>] [--allow-commit <sha>]... [--] <test-paths...>" >&2
          exit 1
        }

        red_sha="$(git rev-parse --verify "${red_commit}^{commit}" 2>/dev/null)" || {
          echo "[HALT] Cannot resolve RED_COMMIT: ${red_commit}" >&2; exit 1
        }
        end_sha="$(git rev-parse --verify "${end_ref}^{commit}" 2>/dev/null)" || {
          echo "[HALT] Cannot resolve end ref: ${end_ref}" >&2; exit 1
        }
        if ! git merge-base --is-ancestor "$red_sha" "$end_sha"; then
          echo "[TAMPERING] RED_COMMIT (${red_commit}) is not an ancestor of ${end_ref}" >&2
          exit 1
        fi

        allowed_commits=()
        for allow_ref in "${explicit_allow_commits[@]}"; do
          allow_sha="$(git rev-parse --verify "${allow_ref}^{commit}" 2>/dev/null)" || {
            echo "[HALT] Cannot resolve --allow-commit SHA: ${allow_ref}" >&2; exit 1
          }
          allowed_commits+=("$allow_sha")
        done

        if (( explicit_scope == 0 )) && [[ -s "${pdir}/test-results.md" ]]; then
          test_commit="$(extract_meta_field "${pdir}/test-results.md" "TEST_COMMIT" | tr -d '[:space:]')"
          if [[ -n "$test_commit" && "$test_commit" != "N/A" ]]; then
            coder_commit=""
            [[ -s "${pdir}/changes.md" ]] && coder_commit="$(extract_meta_field "${pdir}/changes.md" "COMMIT" | tr -d '[:space:]')"
            coder_sha=""
            [[ -n "$coder_commit" && "$coder_commit" != "N/A" ]] && coder_sha="$(git rev-parse --verify "${coder_commit}^{commit}" 2>/dev/null || true)"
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
          for allowed in "${allowed_commits[@]:-}"; do
            if [[ "$c" == "$allowed" ]]; then
              skip=1; break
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

        (( tampered == 1 )) && exit 1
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
        all|test|typecheck|lint|build) check_type="$1"; shift ;;
        --cmd) custom_cmd="${2:?Missing command after --cmd}"; shift 2 ;;
        --cmd=*) custom_cmd="${1#--cmd=}"; shift ;;
        *) [[ -z "$target_dir" ]] && target_dir="$1"; shift ;;
      esac
    done

    main_root="$(resolve_main_root)"
    wt_root="$(resolve_current_root)"
    bootstrap_worktree "$main_root" "$wt_root"

    if [[ -z "$custom_cmd" ]]; then
      custom_cmd="$(run_json_helper repo-override "$main_root" check_cmd 2>/dev/null || true)"
    fi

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
  config-env                                               Emit shell-safe env vars from ~/.config/orchestration/config.json
  role-chain <role>                                        Print ordered primary + fallback profiles (profile|agent|args)
  capability <name>                                        Resolve installed capability skill path (e.g. adr, ui_web, ship)
  doctor                                                   Validate config, runtime CLI, agent binaries, and capability skills
  init [--json] <feature-slug>                             Initialize pipeline workspace and configure git info/exclude
  resolve [--json] [feature-slug]                          Resolve paths & safely bootstrap child worktree
  bootstrap-worktree                                       Bootstrap untracked .env*, node_modules, uv/skills in child worktree
  inventory                                                Auto-detect repo base branch, PR provider, rules, stacks & capabilities
  verify-handoff <slug> <spec|brief|red|coder|tester-p2|reviewer|output|anti-tamper>
                                                           Verify handoffs (YAML frontmatter or legacy Line-1) & anti-tamper
  run-checks [all|test|typecheck|lint|build] [target_dir] [--cmd "<cmd>"]
                                                           Run scoped polyglot checks with isolated per-run logs
EOF
    ;;
esac
