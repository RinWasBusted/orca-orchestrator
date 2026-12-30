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
  local tilde="~"
  if [[ "$p" == "$tilde" ]]; then
    printf "%s" "$HOME"
  elif [[ "$p" == "${tilde}/"* ]]; then
    printf "%s/%s" "$HOME" "${p#~/}"
  else
    printf "%s" "$p"
  fi
}

# Portable JSON query helper using node -> python3 fallback (ORCA_JSON_RUNTIME=node|python3 overrides for testing).
# Passes CONFIG_FILE as argv[1] and an expression/mode as argv[2..].
run_json_helper() {
  local mode="$1"
  shift
  local prefer="${ORCA_JSON_RUNTIME:-auto}"
  local use_rt=""
  if [[ "$prefer" == "node" ]] && command -v node >/dev/null 2>&1; then
    use_rt="node"
  elif [[ "$prefer" == "python3" ]] && command -v python3 >/dev/null 2>&1; then
    use_rt="python3"
  elif command -v node >/dev/null 2>&1; then
    use_rt="node"
  elif command -v python3 >/dev/null 2>&1; then
    use_rt="python3"
  fi

  local repo_root_env=""
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    repo_root_env="$(git worktree list --porcelain | head -n 1 | sed 's/^worktree //' 2>/dev/null || pwd)"
  else
    repo_root_env="$(pwd)"
  fi

  if [[ "$use_rt" == "node" ]]; then
    ORCA_HELPER_SKILL_DIR="$SKILL_DIR" ORCA_HELPER_REPO_ROOT="$repo_root_env" node - "$CONFIG_FILE" "$mode" "$@" <<'NODE_EOF'
const fs = require("fs");
const os = require("os");
const path = require("path");

const cfgPath = process.argv[2];
const mode = process.argv[3];
const args = process.argv.slice(4);
const skillDir = process.env.ORCA_HELPER_SKILL_DIR || "";
const repoRoot = process.env.ORCA_HELPER_REPO_ROOT || "";
const siblingSkillsRoot = skillDir ? path.dirname(skillDir) : "";
const cfgDir = path.dirname(cfgPath);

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

const DEFAULT_SKILL_ROOTS = [
  "~/.gemini/config/skills",
  "~/.agents/skills",
  "~/.claude/skills",
  "~/.codex/skills",
  "~/.cursor/skills",
  "~/.config/opencode/skills",
];

const DEFAULT_PLUGIN_ROOTS = [
  { path: "~/.gemini/config/plugins", maxDepth: 4, reverseSort: false },
  { path: "~/.claude/plugins/cache", maxDepth: 6, reverseSort: true },
  { path: "~/.codex/plugins", maxDepth: 4, reverseSort: false },
  { path: "~/.agents/plugins", maxDepth: 4, reverseSort: false },
  { path: "~/.cursor/plugins", maxDepth: 4, reverseSort: false },
];

const DEFAULT_CAP_CANDIDATES = {
  setup: ["setup", "orchestration-setup"],
  adr: ["adr"],
  ui_web: ["ui-verify", "webapp-testing"],
  ui_mobile: ["rn-testing", "mobile-verify"],
  ship: ["ship"],
  code_review: ["pr-review", "code-review-and-quality"],
  e2e_web: ["playwright-best-practices", "webapp-testing"],
};

const KNOWN_CAP_KEYS = ["setup", "adr", "ui_web", "ui_mobile", "ship", "code_review", "e2e_web"];

const safeReaddir = (dir) => {
  try {
    return fs.readdirSync(dir, { withFileTypes: true });
  } catch {
    return [];
  }
};

const isDirOrDirLink = (dirPath, entry) => {
  if (entry.isDirectory()) return true;
  if (entry.isSymbolicLink()) {
    try {
      return fs.statSync(path.join(dirPath, entry.name)).isDirectory();
    } catch {
      return false;
    }
  }
  return false;
};

const scanSkillDir = (rootDir, maxDepth, reverseSort, indexMap) => {
  if (!rootDir || !fs.existsSync(rootDir)) return;
  const walk = (dir, depth) => {
    if (depth > maxDepth) return;
    const entries = safeReaddir(dir).sort((a, b) =>
      reverseSort ? b.name.localeCompare(a.name) : a.name.localeCompare(b.name)
    );
    for (const ent of entries) {
      if (ent.name === ".git" || ent.name === "node_modules" || ent.name === ".pipeline") continue;
      const full = path.join(dir, ent.name);
      if (ent.name === "SKILL.md" && !isDirOrDirLink(dir, ent)) {
        const sname = path.basename(dir);
        if (sname && !indexMap.has(sname)) {
          indexMap.set(sname, full);
        }
      } else if (depth < maxDepth && isDirOrDirLink(dir, ent)) {
        walk(full, depth + 1);
      }
    }
  };
  walk(rootDir, 0);
};

let cachedSkillIndex = null;
const buildSkillIndex = () => {
  if (cachedSkillIndex) return cachedSkillIndex;
  const index = new Map();
  if (siblingSkillsRoot) {
    scanSkillDir(siblingSkillsRoot, 2, false, index);
  }
  const roots = getPath(cfg, "skill_search_roots", DEFAULT_SKILL_ROOTS);
  if (Array.isArray(roots)) {
    for (const r of roots) {
      scanSkillDir(expand(r), 3, false, index);
    }
  }
  for (const pr of DEFAULT_PLUGIN_ROOTS) {
    scanSkillDir(expand(pr.path), pr.maxDepth, pr.reverseSort, index);
  }
  cachedSkillIndex = index;
  return index;
};

const findFirstSkill = (candidates) => {
  const idx = buildSkillIndex();
  for (const c of candidates) {
    if (c && idx.has(c)) return idx.get(c);
  }
  return "";
};

const looksLikePath = (val) =>
  val.includes("/") || val.includes("\\") || val.startsWith("~") || val.startsWith(".");

const resolveCapability = (capName) => {
  const capsObj = cfg && typeof cfg.capabilities === "object" && cfg.capabilities !== null ? cfg.capabilities : {};
  const hasKey = Object.prototype.hasOwnProperty.call(capsObj, capName);
  const raw = hasKey ? capsObj[capName] : undefined;
  const defaults = DEFAULT_CAP_CANDIDATES[capName] || [capName];

  if (hasKey && (raw === null || raw === false || raw === "disabled" || raw === "none")) {
    return { path: "", source: "disabled", configured: "" };
  }

  if (typeof raw === "string" && raw.trim() !== "") {
    const val = raw.trim();
    if (val === "auto") {
      const found = findFirstSkill(defaults);
      return { path: found, source: found ? "auto" : "missing", configured: "auto" };
    }
    if (val.startsWith("skill:") || !looksLikePath(val)) {
      const sname = val.startsWith("skill:") ? val.slice(6).trim() : val;
      const found = findFirstSkill([sname]);
      return { path: found, source: found ? "skill-name" : "missing", configured: val };
    }
    const expanded = expand(val);
    if (expanded && fs.existsSync(expanded)) {
      return { path: expanded, source: "configured", configured: expanded };
    }
    const inferred =
      path.basename(expanded) === "SKILL.md"
        ? path.basename(path.dirname(expanded))
        : path.basename(expanded);
    const found = findFirstSkill([inferred, ...defaults]);
    if (found) {
      return { path: found, source: "stale-fallback", configured: expanded };
    }
    return { path: "", source: "missing", configured: expanded };
  }

  const found = findFirstSkill(defaults);
  return { path: found, source: found ? "discovered" : "missing", configured: "" };
};

const parseWorkflowMeta = (filePath, sourceLabel) => {
  let raw = "";
  try {
    raw = fs.readFileSync(filePath, "utf8");
  } catch {
    return null;
  }
  const stem = path.basename(filePath, ".md");
  let modeVal = stem.toUpperCase().replace(/[^A-Z0-9]+/g, "_");
  let wsDefault = "current";
  let summary = "";

  const fm = raw.match(/^---\r?\n([\s\S]*?)\r?\n---/);
  if (fm) {
    const block = fm[1];
    const mMode = block.match(/^mode:\s*(.+)$/m);
    const mWs = block.match(/^workspace_default:\s*(.+)$/m);
    const mSum = block.match(/^summary:\s*(.+)$/m);
    if (mMode) modeVal = mMode[1].trim().replace(/^["']|["']$/g, "");
    if (mWs) wsDefault = mWs[1].trim().replace(/^["']|["']$/g, "");
    if (mSum) summary = mSum[1].trim().replace(/^["']|["']$/g, "");
  }
  if (!summary) {
    const heading = raw.match(/^#\s+(.+)$/m);
    summary = heading ? heading[1].trim() : stem;
  }
  return { mode: modeVal, source: sourceLabel, workspace_default: wsDefault, summary, path: filePath };
};

const ROLE_FALLBACK_PARENT = {
  sdd_coder: "coder",
  coder: "worker",
  tester_red: "tester",
  tester: "worker",
  reviewer: "worker",
  orchestrator: "reviewer",
  fast_worker: "worker",
};

const resolveRoleObj = (roleName) => {
  const direct = getPath(cfg, `roles.${roleName}`, null) || getPath(cfg, `custom_roles.${roleName}`, null);
  if (direct) return direct;
  let cur = ROLE_FALLBACK_PARENT[roleName];
  const seen = new Set([roleName]);
  while (cur && !seen.has(cur)) {
    seen.add(cur);
    const parentObj = getPath(cfg, `roles.${cur}`, null) || getPath(cfg, `custom_roles.${cur}`, null);
    if (parentObj) return parentObj;
    cur = ROLE_FALLBACK_PARENT[cur];
  }
  return null;
};

const checkWorkflowFrontmatter = (filePath) => {
  let raw = "";
  try {
    raw = fs.readFileSync(filePath, "utf8");
  } catch {
    return ["unreadable"];
  }
  const fm = raw.match(/^---\r?\n([\s\S]*?)\r?\n---/);
  if (!fm) return ["frontmatter"];
  const block = fm[1];
  const missing = [];
  if (!/^mode:\s*\S+/m.test(block)) missing.push("mode");
  if (!/^workspace_default:\s*\S+/m.test(block)) missing.push("workspace_default");
  if (!/^summary:\s*\S+/m.test(block)) missing.push("summary");
  return missing;
};

const collectPackRoots = () => {
  const roots = [];
  if (repoRoot) {
    const repoCfgDir = path.join(repoRoot, ".orchestration");
    if (fs.existsSync(repoCfgDir) && fs.statSync(repoCfgDir).isDirectory()) {
      roots.push(repoCfgDir);
    }
  }
  if (fs.existsSync(cfgDir) && fs.statSync(cfgDir).isDirectory()) {
    roots.push(cfgDir);
  }
  const cfgPacks = getPath(cfg, "workflow_packs", []);
  if (Array.isArray(cfgPacks)) {
    for (const p of cfgPacks) {
      const exp = expand(p);
      if (exp && fs.existsSync(exp) && fs.statSync(exp).isDirectory()) {
        roots.push(exp);
      }
    }
  }
  if (skillDir && fs.existsSync(skillDir)) {
    roots.push(skillDir);
  }
  return roots;
};

const resolvePackAsset = (kind, name) => {
  if (!name) return "";
  const candidates =
    kind === "templates" ? [`${name}-template.md`, `${name}.md`, name] : [`${name}.md`, name];
  for (const root of collectPackRoots()) {
    const subDir = path.join(root, kind);
    if (!fs.existsSync(subDir)) continue;
    for (const cand of candidates) {
      const full = path.join(subDir, cand);
      try {
        if (fs.existsSync(full) && fs.statSync(full).isFile()) return full;
      } catch {
        // ignore stat errors
      }
    }
  }
  return "";
};

const collectWorkflows = () => {
  const byMode = new Map();
  const packDirs = [];

  if (skillDir) {
    const builtinDir = path.join(skillDir, "workflows");
    if (fs.existsSync(builtinDir)) {
      for (const ent of safeReaddir(builtinDir).sort((a, b) => a.name.localeCompare(b.name))) {
        if (!ent.name.endsWith(".md")) continue;
        const meta = parseWorkflowMeta(path.join(builtinDir, ent.name), "builtin");
        if (meta) byMode.set(meta.mode, meta);
      }
    }
  }

  const cfgPacks = getPath(cfg, "workflow_packs", []);
  const candidatePackDirs = [];
  if (Array.isArray(cfgPacks)) {
    for (const p of cfgPacks) {
      const exp = expand(p);
      if (exp && fs.existsSync(exp) && fs.statSync(exp).isDirectory()) {
        candidatePackDirs.push({ dir: exp, label: path.basename(exp) || "pack" });
      }
    }
  }
  const userDropIn = path.join(cfgDir, "workflows");
  if (fs.existsSync(userDropIn) && fs.statSync(userDropIn).isDirectory()) {
    candidatePackDirs.push({ dir: userDropIn, label: "user-workflows" });
  }
  if (repoRoot) {
    const repoDropIn = path.join(repoRoot, ".orchestration", "workflows");
    if (fs.existsSync(repoDropIn) && fs.statSync(repoDropIn).isDirectory()) {
      candidatePackDirs.push({ dir: repoDropIn, label: "repo-workflows" });
    }
  }

  const seenDirs = new Set();
  for (const item of candidatePackDirs) {
    const real = path.resolve(item.dir);
    if (seenDirs.has(real)) continue;
    seenDirs.add(real);
    packDirs.push(real);

    const subWf = path.join(real, "workflows");
    const scanDirs = fs.existsSync(subWf) && fs.statSync(subWf).isDirectory() ? [subWf, real] : [real];
    for (const sd of scanDirs) {
      for (const ent of safeReaddir(sd).sort((a, b) => a.name.localeCompare(b.name))) {
        if (!ent.name.endsWith(".md")) continue;
        if (ent.name === "README.md" || ent.name === "SKILL.md") continue;
        const full = path.join(sd, ent.name);
        if (isDirOrDirLink(sd, ent)) continue;
        const meta = parseWorkflowMeta(full, item.label);
        if (meta) byMode.set(meta.mode, meta);
      }
    }
  }

  return { workflows: Array.from(byMode.values()), packDirs };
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
  const roleObj = resolveRoleObj(roleName);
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

if (mode === "resolve-pack-asset") {
  const resolved = resolvePackAsset(args[0], args[1]);
  if (resolved) {
    process.stdout.write(resolved);
    process.exit(0);
  }
  process.exit(1);
}

if (mode === "list-cap-dirs") {
  const extraKeys =
    cfg && cfg.capabilities && typeof cfg.capabilities === "object"
      ? Object.keys(cfg.capabilities).filter((k) => !KNOWN_CAP_KEYS.includes(k))
      : [];
  const seenDirs = new Set();
  for (const k of [...KNOWN_CAP_KEYS, ...extraKeys]) {
    const res = resolveCapability(k);
    if (res.path) {
      const d = path.dirname(res.path);
      if (!seenDirs.has(d)) {
        seenDirs.add(d);
        process.stdout.write(d + "\n");
      }
    }
  }
  process.exit(0);
}

if (mode === "capability") {
  const res = resolveCapability(args[0]);
  if (res.path) {
    process.stdout.write(res.path);
    process.exit(0);
  }
  process.exit(1);
}

if (mode === "discover") {
  const jsonOut = args.includes("--json");
  const idx = buildSkillIndex();
  const skillsObj = Object.fromEntries(Array.from(idx.entries()).sort((a, b) => a[0].localeCompare(b[0])));
  const capsObj = {};
  const extraCapKeys =
    cfg && cfg.capabilities && typeof cfg.capabilities === "object"
      ? Object.keys(cfg.capabilities).filter((k) => !KNOWN_CAP_KEYS.includes(k))
      : [];
  for (const k of [...KNOWN_CAP_KEYS, ...extraCapKeys]) {
    capsObj[k] = resolveCapability(k);
  }
  const { workflows, packDirs } = collectWorkflows();
  if (jsonOut) {
    process.stdout.write(
      JSON.stringify({ skills: skillsObj, capabilities: capsObj, workflow_packs: packDirs, workflows }, null, 2) + "\n"
    );
  } else {
    process.stdout.write("=== DISCOVERED SKILLS ===\n");
    for (const [k, v] of Object.entries(skillsObj)) {
      process.stdout.write(`SKILL:${k}=${v}\n`);
    }
    process.stdout.write("=== RESOLVED CAPABILITIES ===\n");
    for (const [k, v] of Object.entries(capsObj)) {
      process.stdout.write(`CAP:${k}=${v.path || "MISSING"} (${v.source})\n`);
    }
    process.stdout.write("=== WORKFLOW PACKS ===\n");
    for (const wf of workflows) {
      process.stdout.write(`WORKFLOW:${wf.mode}|${wf.source}|${wf.workspace_default}|${wf.path}\n`);
    }
  }
  process.exit(0);
}

if (mode === "list-workflows") {
  const jsonOut = args.includes("--json");
  const { workflows } = collectWorkflows();
  if (jsonOut) {
    process.stdout.write(JSON.stringify(workflows, null, 2) + "\n");
  } else {
    for (const wf of workflows) {
      process.stdout.write(`${wf.mode}\t${wf.source}\t${wf.workspace_default}\t${wf.summary}\t${wf.path}\n`);
    }
  }
  process.exit(0);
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
  out.RUNTIME_ADAPTER = String(getPath(cfg, "runtime.adapter", ""));
  out.PIPELINE_ROOT_SPEC = String(getPath(cfg, "pipeline.root", ".pipeline"));
  out.DEFAULT_SDD_MODE = String(getPath(cfg, "workflow.default_sdd_mode", "FULL_SDD"));
  out.MAX_FIX_ROUNDS = String(getPath(cfg, "workflow.max_fix_rounds", 2));
  out.GATE_1_DEFAULT = String(getPath(cfg, "workflow.gates.gate1", "require_approval"));
  out.GATE_2_DEFAULT = String(getPath(cfg, "workflow.gates.gate2", "require_approval"));
  out.ALLOW_COORDINATOR_HOTFIX = getPath(cfg, "workflow.allow_coordinator_hotfix", false) ? "true" : "false";
  out.AUTONOMY_PREFIX = String(getPath(cfg, "workflow.autonomy_prefix", ""));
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
    ORCHESTRATOR: "orchestrator",
  };
  for (const [envPrefix, roleKey] of Object.entries(roleMap)) {
    const r = resolveRoleObj(roleKey);
    const prof = r && r.profile ? profiles[r.profile] : null;
    out[`${envPrefix}_AGENT`] = prof && prof.agent ? String(prof.agent) : "";
    out[`${envPrefix}_MODEL_ARGS`] = prof && prof.args ? String(prof.args) : "";
    const fb = r && Array.isArray(r.fallback) ? r.fallback : [];
    out[`${envPrefix}_FALLBACK`] = fb.join(",");
  }

  for (const k of KNOWN_CAP_KEYS) {
    const res = resolveCapability(k);
    out[`CAP_${k.toUpperCase()}`] = res.path || "";
  }

  const overlays = getPath(cfg, "policy_overlays", []);
  out.POLICY_OVERLAYS = Array.isArray(overlays)
    ? overlays.map(expand).filter((p) => p && fs.existsSync(p)).join(",")
    : "";

  const { workflows, packDirs } = collectWorkflows();
  out.WORKFLOW_PACKS = packDirs.join(",");
  out.EXTRA_WORKFLOWS = workflows
    .filter((w) => w.source !== "builtin")
    .map((w) => `${w.mode}=${w.path}`)
    .join(",");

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
    process.stdout.write(`PROFILE\t${pname}\t${p.agent || ""}\t\t\n`);
  }
  const checkRoleEntries = (obj, isCustom) => {
    if (!obj || typeof obj !== "object") return;
    for (const [rname, r] of Object.entries(obj)) {
      if (!r || typeof r !== "object") continue;
      const issues = [];
      if (!r.profile || !profiles[r.profile]) {
        issues.push(`unknown profile '${r.profile || ""}'`);
      }
      if (Array.isArray(r.fallback)) {
        for (const fb of r.fallback) {
          if (!profiles[fb]) issues.push(`unknown fallback profile '${fb}'`);
        }
      }
      if (isCustom) {
        const promptExp = expand(r.prompt);
        if (!promptExp || !fs.existsSync(promptExp)) {
          issues.push(`missing prompt file '${r.prompt || ""}'`);
        }
      }
      if (issues.length > 0) {
        process.stdout.write(`ROLE_CHECK\t${rname}\twarn\t${issues.join("; ")}\t\n`);
      } else {
        process.stdout.write(`ROLE_CHECK\t${rname}\tok\tprofile '${r.profile}'\t\n`);
      }
    }
  };
  checkRoleEntries(getPath(cfg, "roles", {}), false);
  checkRoleEntries(getPath(cfg, "custom_roles", {}), true);
  const caps = getPath(cfg, "capabilities", {});
  for (const cname of Object.keys(caps)) {
    const res = resolveCapability(cname);
    if (res.source === "disabled") continue;
    process.stdout.write(`CAP\t${cname}\t${res.source}\t${res.path || ""}\t${res.configured || ""}\n`);
  }
  const { workflows } = collectWorkflows();
  for (const wf of workflows) {
    if (wf.source !== "builtin") {
      process.stdout.write(`WORKFLOW\t${wf.mode}\t${wf.source}\t${wf.path}\t\n`);
      const missing = checkWorkflowFrontmatter(wf.path);
      if (missing.length > 0) {
        process.stdout.write(`WORKFLOW_WARN\t${wf.mode}\t${wf.source}\t${wf.path}\t${missing.join(",")}\n`);
      }
    }
  }
  process.exit(0);
}
NODE_EOF
  elif [[ "$use_rt" == "python3" ]]; then
    ORCA_HELPER_SKILL_DIR="$SKILL_DIR" ORCA_HELPER_REPO_ROOT="$repo_root_env" python3 - "$CONFIG_FILE" "$mode" "$@" <<'PY_EOF'
import json, os, re, sys

cfg_path = sys.argv[1]
mode = sys.argv[2]
args = sys.argv[3:]
skill_dir = os.environ.get("ORCA_HELPER_SKILL_DIR", "")
repo_root = os.environ.get("ORCA_HELPER_REPO_ROOT", "")
sibling_skills_root = os.path.dirname(skill_dir) if skill_dir else ""
cfg_dir = os.path.dirname(cfg_path)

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

DEFAULT_SKILL_ROOTS = [
    "~/.gemini/config/skills",
    "~/.agents/skills",
    "~/.claude/skills",
    "~/.codex/skills",
    "~/.cursor/skills",
    "~/.config/opencode/skills",
]

DEFAULT_PLUGIN_ROOTS = [
    ("~/.gemini/config/plugins", 4, False),
    ("~/.claude/plugins/cache", 6, True),
    ("~/.codex/plugins", 4, False),
    ("~/.agents/plugins", 4, False),
    ("~/.cursor/plugins", 4, False),
]

DEFAULT_CAP_CANDIDATES = {
    "setup": ["setup", "orchestration-setup"],
    "adr": ["adr"],
    "ui_web": ["ui-verify", "webapp-testing"],
    "ui_mobile": ["rn-testing", "mobile-verify"],
    "ship": ["ship"],
    "code_review": ["pr-review", "code-review-and-quality"],
    "e2e_web": ["playwright-best-practices", "webapp-testing"],
}

KNOWN_CAP_KEYS = ["setup", "adr", "ui_web", "ui_mobile", "ship", "code_review", "e2e_web"]

def scan_skill_dir(root_dir, max_depth, reverse_sort, index_map):
    if not root_dir or not os.path.isdir(root_dir):
        return
    def walk(cur_dir, depth):
        if depth > max_depth:
            return
        try:
            names = sorted(os.listdir(cur_dir), reverse=reverse_sort)
        except OSError:
            return
        for name in names:
            if name in (".git", "node_modules", ".pipeline"):
                continue
            full = os.path.join(cur_dir, name)
            if name == "SKILL.md" and os.path.isfile(full):
                sname = os.path.basename(cur_dir)
                if sname and sname not in index_map:
                    index_map[sname] = full
            elif depth < max_depth and os.path.isdir(full):
                walk(full, depth + 1)
    walk(root_dir, 0)

_cached_skill_index = None
def build_skill_index():
    global _cached_skill_index
    if _cached_skill_index is not None:
        return _cached_skill_index
    idx = {}
    if sibling_skills_root:
        scan_skill_dir(sibling_skills_root, 2, False, idx)
    roots = get_path(cfg, "skill_search_roots", DEFAULT_SKILL_ROOTS)
    if isinstance(roots, list):
        for r in roots:
            scan_skill_dir(expand(r), 3, False, idx)
    for pr_path, max_d, rev in DEFAULT_PLUGIN_ROOTS:
        scan_skill_dir(expand(pr_path), max_d, rev, idx)
    _cached_skill_index = idx
    return idx

def find_first_skill(candidates):
    idx = build_skill_index()
    for c in candidates:
        if c and c in idx:
            return idx[c]
    return ""

def looks_like_path(val):
    return ("/" in val) or ("\\" in val) or val.startswith("~") or val.startswith(".")

def resolve_capability(cap_name):
    caps_obj = cfg.get("capabilities", {}) if isinstance(cfg, dict) and isinstance(cfg.get("capabilities"), dict) else {}
    has_key = cap_name in caps_obj
    raw = caps_obj.get(cap_name) if has_key else None
    defaults = DEFAULT_CAP_CANDIDATES.get(cap_name, [cap_name])

    if has_key and (raw is None or raw is False or raw in ("disabled", "none")):
        return {"path": "", "source": "disabled", "configured": ""}

    if isinstance(raw, str) and raw.strip() != "":
        val = raw.strip()
        if val == "auto":
            found = find_first_skill(defaults)
            return {"path": found, "source": "auto" if found else "missing", "configured": "auto"}
        if val.startswith("skill:") or not looks_like_path(val):
            sname = val[6:].strip() if val.startswith("skill:") else val
            found = find_first_skill([sname])
            return {"path": found, "source": "skill-name" if found else "missing", "configured": val}
        expanded = expand(val)
        if expanded and os.path.isfile(expanded):
            return {"path": expanded, "source": "configured", "configured": expanded}
        inferred = os.path.basename(os.path.dirname(expanded)) if os.path.basename(expanded) == "SKILL.md" else os.path.basename(expanded)
        found = find_first_skill([inferred] + list(defaults))
        if found:
            return {"path": found, "source": "stale-fallback", "configured": expanded}
        return {"path": "", "source": "missing", "configured": expanded}

    found = find_first_skill(defaults)
    return {"path": found, "source": "discovered" if found else "missing", "configured": ""}

def parse_workflow_meta(file_path, source_label):
    try:
        with open(file_path, "r", encoding="utf-8") as f:
            raw = f.read()
    except OSError:
        return None
    stem = os.path.splitext(os.path.basename(file_path))[0]
    mode_val = re.sub(r"[^A-Z0-9]+", "_", stem.upper())
    ws_default = "current"
    summary = ""
    fm = re.match(r"^---\r?\n([\s\S]*?)\r?\n---", raw)
    if fm:
        block = fm.group(1)
        m_mode = re.search(r"^mode:\s*(.+)$", block, re.M)
        m_ws = re.search(r"^workspace_default:\s*(.+)$", block, re.M)
        m_sum = re.search(r"^summary:\s*(.+)$", block, re.M)
        if m_mode:
            mode_val = m_mode.group(1).strip().strip("\"'")
        if m_ws:
            ws_default = m_ws.group(1).strip().strip("\"'")
        if m_sum:
            summary = m_sum.group(1).strip().strip("\"'")
    if not summary:
        hd = re.search(r"^#\s+(.+)$", raw, re.M)
        summary = hd.group(1).strip() if hd else stem
    return {"mode": mode_val, "source": source_label, "workspace_default": ws_default, "summary": summary, "path": file_path}

ROLE_FALLBACK_PARENT = {
    "sdd_coder": "coder",
    "coder": "worker",
    "tester_red": "tester",
    "tester": "worker",
    "reviewer": "worker",
    "orchestrator": "reviewer",
    "fast_worker": "worker",
}

def resolve_role_obj(role_name):
    direct = get_path(cfg, f"roles.{role_name}", None) or get_path(cfg, f"custom_roles.{role_name}", None)
    if isinstance(direct, dict):
        return direct
    cur = ROLE_FALLBACK_PARENT.get(role_name)
    seen = {role_name}
    while cur and cur not in seen:
        seen.add(cur)
        parent_obj = get_path(cfg, f"roles.{cur}", None) or get_path(cfg, f"custom_roles.{cur}", None)
        if isinstance(parent_obj, dict):
            return parent_obj
        cur = ROLE_FALLBACK_PARENT.get(cur)
    return None

def check_workflow_frontmatter(file_path):
    try:
        with open(file_path, "r", encoding="utf-8") as f:
            raw = f.read()
    except OSError:
        return ["unreadable"]
    fm = re.match(r"^---\r?\n([\s\S]*?)\r?\n---", raw)
    if not fm:
        return ["frontmatter"]
    block = fm.group(1)
    missing = []
    if not re.search(r"^mode:\s*\S+", block, re.M):
        missing.append("mode")
    if not re.search(r"^workspace_default:\s*\S+", block, re.M):
        missing.append("workspace_default")
    if not re.search(r"^summary:\s*\S+", block, re.M):
        missing.append("summary")
    return missing

def collect_pack_roots():
    roots = []
    if repo_root:
        repo_cfg = os.path.join(repo_root, ".orchestration")
        if os.path.isdir(repo_cfg):
            roots.append(repo_cfg)
    if os.path.isdir(cfg_dir):
        roots.append(cfg_dir)
    cfg_packs = get_path(cfg, "workflow_packs", [])
    if isinstance(cfg_packs, list):
        for p in cfg_packs:
            exp = expand(p)
            if exp and os.path.isdir(exp):
                roots.append(exp)
    if skill_dir and os.path.isdir(skill_dir):
        roots.append(skill_dir)
    return roots

def resolve_pack_asset(kind, name):
    if not name:
        return ""
    cands = [f"{name}-template.md", f"{name}.md", name] if kind == "templates" else [f"{name}.md", name]
    for root in collect_pack_roots():
        sub_dir = os.path.join(root, kind)
        if not os.path.isdir(sub_dir):
            continue
        for cand in cands:
            full = os.path.join(sub_dir, cand)
            if os.path.isfile(full):
                return full
    return ""

def collect_workflows():
    by_mode = {}
    order = []
    pack_dirs = []

    def put(meta):
        if not meta:
            return
        if meta["mode"] not in by_mode:
            order.append(meta["mode"])
        by_mode[meta["mode"]] = meta

    if skill_dir:
        builtin_dir = os.path.join(skill_dir, "workflows")
        if os.path.isdir(builtin_dir):
            for name in sorted(os.listdir(builtin_dir)):
                if name.endswith(".md"):
                    put(parse_workflow_meta(os.path.join(builtin_dir, name), "builtin"))

    cfg_packs = get_path(cfg, "workflow_packs", [])
    cand_dirs = []
    if isinstance(cfg_packs, list):
        for p in cfg_packs:
            exp = expand(p)
            if exp and os.path.isdir(exp):
                cand_dirs.append((exp, os.path.basename(exp) or "pack"))
    user_drop_in = os.path.join(cfg_dir, "workflows")
    if os.path.isdir(user_drop_in):
        cand_dirs.append((user_drop_in, "user-workflows"))
    if repo_root:
        repo_drop_in = os.path.join(repo_root, ".orchestration", "workflows")
        if os.path.isdir(repo_drop_in):
            cand_dirs.append((repo_drop_in, "repo-workflows"))

    seen_dirs = set()
    for pdir, label in cand_dirs:
        real = os.path.abspath(pdir)
        if real in seen_dirs:
            continue
        seen_dirs.add(real)
        pack_dirs.append(real)
        sub_wf = os.path.join(real, "workflows")
        scan_dirs = [sub_wf, real] if os.path.isdir(sub_wf) else [real]
        for sd in scan_dirs:
            try:
                names = sorted(os.listdir(sd))
            except OSError:
                continue
            for name in names:
                if not name.endswith(".md") or name in ("README.md", "SKILL.md"):
                    continue
                full = os.path.join(sd, name)
                if os.path.isfile(full):
                    put(parse_workflow_meta(full, label))

    return [by_mode[m] for m in order], pack_dirs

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
    role_obj = resolve_role_obj(role_name)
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
elif mode == "resolve-pack-asset":
    resolved = resolve_pack_asset(args[0], args[1])
    if resolved:
        sys.stdout.write(resolved)
        sys.exit(0)
    sys.exit(1)
elif mode == "list-cap-dirs":
    extra_keys = [k for k in (cfg.get("capabilities", {}) if isinstance(cfg, dict) and isinstance(cfg.get("capabilities"), dict) else {}) if k not in KNOWN_CAP_KEYS]
    seen_dirs = set()
    for k in KNOWN_CAP_KEYS + extra_keys:
        res = resolve_capability(k)
        if res["path"]:
            d = os.path.dirname(res["path"])
            if d not in seen_dirs:
                seen_dirs.add(d)
                sys.stdout.write(d + "\n")
elif mode == "capability":
    res = resolve_capability(args[0])
    if res["path"]:
        sys.stdout.write(res["path"])
        sys.exit(0)
    sys.exit(1)
elif mode == "discover":
    json_out = "--json" in args
    idx = build_skill_index()
    skills_obj = {k: idx[k] for k in sorted(idx.keys())}
    extra_keys = [k for k in (cfg.get("capabilities", {}) if isinstance(cfg, dict) and isinstance(cfg.get("capabilities"), dict) else {}) if k not in KNOWN_CAP_KEYS]
    caps_obj = {k: resolve_capability(k) for k in KNOWN_CAP_KEYS + extra_keys}
    workflows, pack_dirs = collect_workflows()
    if json_out:
        sys.stdout.write(json.dumps({"skills": skills_obj, "capabilities": caps_obj, "workflow_packs": pack_dirs, "workflows": workflows}, indent=2) + "\n")
    else:
        sys.stdout.write("=== DISCOVERED SKILLS ===\n")
        for k, v in skills_obj.items():
            sys.stdout.write(f"SKILL:{k}={v}\n")
        sys.stdout.write("=== RESOLVED CAPABILITIES ===\n")
        for k, v in caps_obj.items():
            sys.stdout.write(f"CAP:{k}={v['path'] or 'MISSING'} ({v['source']})\n")
        sys.stdout.write("=== WORKFLOW PACKS ===\n")
        for wf in workflows:
            sys.stdout.write(f"WORKFLOW:{wf['mode']}|{wf['source']}|{wf['workspace_default']}|{wf['path']}\n")
elif mode == "list-workflows":
    json_out = "--json" in args
    workflows, _ = collect_workflows()
    if json_out:
        sys.stdout.write(json.dumps(workflows, indent=2) + "\n")
    else:
        for wf in workflows:
            sys.stdout.write(f"{wf['mode']}\t{wf['source']}\t{wf['workspace_default']}\t{wf['summary']}\t{wf['path']}\n")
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
        "RUNTIME_ADAPTER": str(get_path(cfg, "runtime.adapter", "")),
        "PIPELINE_ROOT_SPEC": str(get_path(cfg, "pipeline.root", ".pipeline")),
        "DEFAULT_SDD_MODE": str(get_path(cfg, "workflow.default_sdd_mode", "FULL_SDD")),
        "MAX_FIX_ROUNDS": str(get_path(cfg, "workflow.max_fix_rounds", 2)),
        "GATE_1_DEFAULT": str(get_path(cfg, "workflow.gates.gate1", "require_approval")),
        "GATE_2_DEFAULT": str(get_path(cfg, "workflow.gates.gate2", "require_approval")),
        "ALLOW_COORDINATOR_HOTFIX": "true" if get_path(cfg, "workflow.allow_coordinator_hotfix", False) else "false",
        "AUTONOMY_PREFIX": str(get_path(cfg, "workflow.autonomy_prefix", "")),
        "STRICT_EVIDENCE": "true" if get_path(cfg, "workflow.strict_evidence", True) else "false",
        "PR_PROVIDER": str(get_path(cfg, "git.pr_provider", "auto")),
        "AUTO_COMMIT": "true" if get_path(cfg, "git.auto_commit", True) else "false",
        "COMMIT_STYLE": str(get_path(cfg, "git.commit_style", "conventional")),
    }
    profiles = get_path(cfg, "profiles", {})
    role_map = {
        "WORKER": "worker", "FAST_WORKER": "fast_worker", "CODER": "coder",
        "SDD_CODER": "sdd_coder", "TESTER_RED": "tester_red", "TESTER": "tester", "REVIEWER": "reviewer",
        "ORCHESTRATOR": "orchestrator",
    }
    for prefix, rkey in role_map.items():
        r = resolve_role_obj(rkey)
        prof = profiles.get(r.get("profile", ""), {}) if isinstance(r, dict) and isinstance(profiles, dict) else {}
        out[f"{prefix}_AGENT"] = str(prof.get("agent", "")) if isinstance(prof, dict) else ""
        out[f"{prefix}_MODEL_ARGS"] = str(prof.get("args", "")) if isinstance(prof, dict) else ""
        fb = r.get("fallback", []) if isinstance(r, dict) else []
        out[f"{prefix}_FALLBACK"] = ",".join(fb) if isinstance(fb, list) else ""
    for k in KNOWN_CAP_KEYS:
        res = resolve_capability(k)
        out[f"CAP_{k.upper()}"] = res["path"] or ""
    overlays = get_path(cfg, "policy_overlays", [])
    out["POLICY_OVERLAYS"] = ",".join(
        p for p in (expand(x) for x in (overlays if isinstance(overlays, list) else []))
        if p and os.path.isfile(p)
    )
    workflows, pack_dirs = collect_workflows()
    out["WORKFLOW_PACKS"] = ",".join(pack_dirs)
    out["EXTRA_WORKFLOWS"] = ",".join(f"{w['mode']}={w['path']}" for w in workflows if w["source"] != "builtin")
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
                sys.stdout.write(f"PROFILE\t{pname}\t{p.get('agent', '')}\t\t\n")
    def check_role_entries(obj, is_custom):
        if not isinstance(obj, dict):
            return
        for rname, r in obj.items():
            if not isinstance(r, dict):
                continue
            issues = []
            prof_name = r.get("profile", "")
            if not prof_name or not (isinstance(profiles, dict) and prof_name in profiles):
                issues.append(f"unknown profile '{prof_name}'")
            for fb in r.get("fallback", []) or []:
                if not (isinstance(profiles, dict) and fb in profiles):
                    issues.append(f"unknown fallback profile '{fb}'")
            if is_custom:
                pexp = expand(r.get("prompt", ""))
                if not pexp or not os.path.isfile(pexp):
                    issues.append(f"missing prompt file '{r.get('prompt', '')}'")
            if issues:
                sys.stdout.write(f"ROLE_CHECK\t{rname}\twarn\t{'; '.join(issues)}\t\n")
            else:
                sys.stdout.write(f"ROLE_CHECK\t{rname}\tok\tprofile '{prof_name}'\t\n")
    check_role_entries(get_path(cfg, "roles", {}), False)
    check_role_entries(get_path(cfg, "custom_roles", {}), True)
    caps = get_path(cfg, "capabilities", {})
    if isinstance(caps, dict):
        for cname in caps.keys():
            res = resolve_capability(cname)
            if res["source"] == "disabled":
                continue
            sys.stdout.write(f"CAP\t{cname}\t{res['source']}\t{res['path']}\t{res['configured']}\n")
    workflows, _ = collect_workflows()
    for wf in workflows:
        if wf["source"] != "builtin":
            sys.stdout.write(f"WORKFLOW\t{wf['mode']}\t{wf['source']}\t{wf['path']}\t\n")
            missing = check_workflow_frontmatter(wf["path"])
            if missing:
                sys.stdout.write(f"WORKFLOW_WARN\t{wf['mode']}\t{wf['source']}\t{wf['path']}\t{','.join(missing)}\n")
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
  for optional_pat in ".agents/" ".agent/" ".claude/" ".codex/" "skills-lock.json"; do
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
    -o -type d \( -name ".agents" -o -name ".agent" -o -name ".claude" -o -name ".codex" \) -print -prune 2>/dev/null)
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

# Collect unique skill directories from explicit --skill args, REQUIRED_SKILLS, and active capabilities.
collect_hook_dirs_for_handoff() {
  local pdir="$1"
  shift || true
  local -a dirs=()

  add_hook_dir() {
    local d="$1"
    [[ -n "$d" && -d "$d" ]] || return 0
    local prev
    for prev in "${dirs[@]:-}"; do
      [[ "$prev" == "$d" ]] && return 0
    done
    dirs+=("$d")
  }

  resolve_skill_to_dir() {
    local item="$1"
    item="${item#"${item%%[![:space:]]*}"}"
    item="${item%"${item##*[![:space:]]}"}"
    item="${item#\`}"
    item="${item%\`}"
    [[ -n "$item" ]] || return 0
    local lower_item
    lower_item="$(printf "%s" "$item" | tr '[:upper:]' '[:lower:]')"
    [[ "$lower_item" == "none" ]] && return 0
    local exp
    exp="$(expand_tilde "$item")"
    if [[ -f "$exp" ]]; then
      add_hook_dir "$(dirname "$exp")"
    elif [[ -d "$exp" && -f "${exp}/SKILL.md" ]]; then
      add_hook_dir "$exp"
    else
      local cap_p
      cap_p="$(run_json_helper capability "$item" 2>/dev/null || true)"
      if [[ -n "$cap_p" && -f "$cap_p" ]]; then
        add_hook_dir "$(dirname "$cap_p")"
      fi
    fi
  }

  if (( $# > 0 )); then
    local raw_sk sk
    for raw_sk in "$@"; do
      [[ -n "$raw_sk" ]] || continue
      IFS=',' read -r -a split_sks <<< "$raw_sk"
      for sk in "${split_sks[@]:-}"; do
        resolve_skill_to_dir "$sk"
      done
    done
  else
    local meta_file req_raw sk
    for meta_file in "${pdir}/spec.md" "${pdir}/brief.md"; do
      if [[ -s "$meta_file" ]]; then
        req_raw="$(extract_meta_field "$meta_file" "REQUIRED_SKILLS" 2>/dev/null || true)"
        if [[ -n "$req_raw" ]]; then
          IFS=',' read -r -a split_sks <<< "$req_raw"
          for sk in "${split_sks[@]:-}"; do
            resolve_skill_to_dir "$sk"
          done
        fi
      fi
    done
    local cap_dir
    while IFS= read -r cap_dir; do
      [[ -n "$cap_dir" ]] || continue
      add_hook_dir "$cap_dir"
    done < <(run_json_helper list-cap-dirs 2>/dev/null || true)
  fi

  if (( ${#dirs[@]} > 0 )); then
    printf "%s\n" "${dirs[@]}"
  fi
}

run_attached_skill_hooks() {
  local stage="$1"
  local pdir="$2"
  local main_root="$3"
  shift 3 || true
  local sdir
  while IFS= read -r sdir; do
    [[ -n "$sdir" ]] || continue
    if [[ -x "${sdir}/scripts/pipeline-hook.sh" ]]; then
      "${sdir}/scripts/pipeline-hook.sh" verify-handoff "$stage" "$pdir" "$main_root"
    fi
  done < <(collect_hook_dirs_for_handoff "$pdir" "$@")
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
    printf 'RUNTIMES_DIR=%q\n' "${SKILL_DIR}/runtimes"
    printf 'HELPER=%q\n' "${SCRIPT_DIR}/pipeline-helper.sh"

    runtime_backend="orca"
    runtime_cli_cfg="auto"
    runtime_adapter_cfg=""
    adapter_name="generic"
    while IFS=$'\t' read -r k v; do
      [[ -n "$k" ]] || continue
      if [[ "$k" == "RUNTIME_BACKEND" ]]; then
        runtime_backend="$v"
      elif [[ "$k" == "RUNTIME_CLI_CMD" ]]; then
        runtime_cli_cfg="$v"
      elif [[ "$k" == "RUNTIME_ADAPTER" ]]; then
        runtime_adapter_cfg="$v"
      elif [[ "$k" == "HARNESS_ADAPTER" ]]; then
        adapter_name="$v"
      fi
      printf '%s=%q\n' "$k" "$v"
    done < <(run_json_helper dump-flat)

    orca_bin="$(resolve_orca_bin "$runtime_cli_cfg")"
    printf 'ORCA_BIN=%q\n' "$orca_bin"
    if [[ "$runtime_backend" == "orca" ]]; then
      printf 'RUNTIME_BIN=%q\n' "$orca_bin"
    else
      printf 'RUNTIME_BIN=%q\n' "$(expand_tilde "$runtime_cli_cfg")"
    fi

    adapter_file="$(expand_tilde "$adapter_name")"
    if [[ ! -f "$adapter_file" ]]; then
      if [[ -f "${SKILL_DIR}/adapters/${adapter_name}.md" ]]; then
        adapter_file="${SKILL_DIR}/adapters/${adapter_name}.md"
      else
        adapter_file="${SKILL_DIR}/adapters/generic.md"
      fi
    fi
    printf 'HARNESS_ADAPTER_FILE=%q\n' "$adapter_file"

    runtime_adapter_file=""
    if [[ -n "$runtime_adapter_cfg" ]]; then
      rt_exp="$(expand_tilde "$runtime_adapter_cfg")"
      if [[ -f "$rt_exp" ]]; then
        runtime_adapter_file="$rt_exp"
      elif [[ -f "${SKILL_DIR}/runtimes/${runtime_adapter_cfg}.md" ]]; then
        runtime_adapter_file="${SKILL_DIR}/runtimes/${runtime_adapter_cfg}.md"
      fi
    fi
    if [[ -z "$runtime_adapter_file" ]]; then
      if [[ -f "${SKILL_DIR}/runtimes/${runtime_backend}.md" ]]; then
        runtime_adapter_file="${SKILL_DIR}/runtimes/${runtime_backend}.md"
      else
        runtime_adapter_file="${SKILL_DIR}/runtimes/orca.md"
      fi
    fi
    printf 'RUNTIME_ADAPTER_FILE=%q\n' "$runtime_adapter_file"
    ;;

  role-chain)
    role_name="${1:?Usage: pipeline-helper.sh role-chain <role>}"
    run_json_helper role-chain "$role_name"
    ;;

  resolve-role)
    role_name="${1:?Usage: pipeline-helper.sh resolve-role <role> [--tier <n>]}"
    shift
    tier=1
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --tier)
          [[ $# -ge 2 ]] || { echo "[HALT] Missing value after --tier" >&2; exit 1; }
          tier="$2"; shift 2 ;;
        --tier=*)
          tier="${1#--tier=}"; shift ;;
        *)
          echo "[HALT] Unknown option for resolve-role: $1" >&2
          exit 1 ;;
      esac
    done

    selected_line="$(run_json_helper role-chain "$role_name" | awk -v n="$tier" 'NR == n { print; exit }')"
    if [[ -z "$selected_line" ]]; then
      echo "[HALT] No configured agent profile (tier ${tier}) for role '${role_name}'. Run /setup or configure profiles/roles in ${CONFIG_FILE}." >&2
      exit 1
    fi

    IFS='|' read -r role_prof role_agent role_args <<< "$selected_line"
    role_prompt=""
    custom_prompt="$(run_json_helper get "custom_roles.${role_name}.prompt" "" 2>/dev/null || true)"
    custom_prompt="$(expand_tilde "$custom_prompt")"
    if [[ -n "$custom_prompt" && -f "$custom_prompt" ]]; then
      role_prompt="$custom_prompt"
    else
      role_prompt="$(run_json_helper resolve-pack-asset roles "$role_name" 2>/dev/null || true)"
    fi

    printf 'ROLE_NAME=%q\n' "$role_name"
    printf 'ROLE_PROFILE=%q\n' "$role_prof"
    printf 'AGENT=%q\n' "$role_agent"
    printf 'MODEL_ARGS=%q\n' "${role_args:-}"
    printf 'ROLE_PROMPT=%q\n' "${role_prompt:-}"
    ;;

  capability)
    cap_name="${1:?Usage: pipeline-helper.sh capability <name>}"
    run_json_helper capability "$cap_name"
    ;;

  discover)
    run_json_helper discover "$@"
    ;;

  list-workflows)
    run_json_helper list-workflows "$@"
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

    runtime_backend="$(run_json_helper get runtime.backend orca 2>/dev/null || echo orca)"
    runtime_cli_cfg="$(run_json_helper get runtime.cli_command auto 2>/dev/null || echo auto)"
    if [[ "$runtime_backend" == "orca" ]]; then
      orca_bin="$(resolve_orca_bin "$runtime_cli_cfg")"
      if command -v "$orca_bin" >/dev/null 2>&1; then
        echo "[OK] Runtime CLI found: ${orca_bin} ($(command -v "$orca_bin"))"
      else
        echo "[WARN] Runtime CLI not found on PATH: ${orca_bin}"
      fi
    else
      echo "[OK] Runtime backend: ${runtime_backend}"
      if [[ -n "$runtime_cli_cfg" && "$runtime_cli_cfg" != "auto" && "$runtime_cli_cfg" != "none" ]]; then
        rt_cmd="$(expand_tilde "$runtime_cli_cfg")"
        if command -v "$rt_cmd" >/dev/null 2>&1; then
          echo "[OK] Runtime CLI found: ${rt_cmd} ($(command -v "$rt_cmd"))"
        else
          echo "[WARN] Runtime CLI not found on PATH: ${rt_cmd}"
        fi
      fi
    fi

    if [[ -f "$CONFIG_FILE" ]]; then
      while IFS=$'\t' read -r kind name detail resolved_val orig_val; do
        [[ -n "$kind" ]] || continue
        if [[ "$kind" == "PROFILE" ]]; then
          if [[ -n "$detail" ]] && command -v "$detail" >/dev/null 2>&1; then
            echo "[OK] Profile '${name}' agent '${detail}' found ($(command -v "$detail"))"
          else
            echo "[WARN] Profile '${name}' agent '${detail}' not found on PATH"
          fi
        elif [[ "$kind" == "ROLE_CHECK" ]]; then
          if [[ "$detail" == "ok" ]]; then
            echo "[OK] Role '${name}' -> ${resolved_val}"
          else
            echo "[WARN] Role '${name}': ${resolved_val}"
          fi
        elif [[ "$kind" == "CAP" ]]; then
          if [[ "$detail" == "configured" && -f "$resolved_val" ]]; then
            echo "[OK] Capability '${name}' -> ${resolved_val}"
          elif [[ ( "$detail" == "auto" || "$detail" == "skill-name" || "$detail" == "discovered" ) && -f "$resolved_val" ]]; then
            echo "[OK] Capability '${name}' (${detail}) -> ${resolved_val}"
          elif [[ "$detail" == "stale-fallback" && -f "$resolved_val" ]]; then
            echo "[WARN] Capability '${name}' configured path missing (${orig_val}); resolved dynamically -> ${resolved_val}"
          else
            echo "[WARN] Capability '${name}' not resolved (configured: ${orig_val:-auto})"
          fi
        elif [[ "$kind" == "WORKFLOW" ]]; then
          echo "[OK] Custom workflow '${name}' (${detail}) -> ${resolved_val}"
        elif [[ "$kind" == "WORKFLOW_WARN" ]]; then
          echo "[WARN] Custom workflow '${name}' (${detail}) missing YAML frontmatter (${orig_val}): ${resolved_val}"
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
    mkdir -p "${pipeline_dir}/outputs" "${pipeline_dir}/tasks" "${pipeline_dir}/logs"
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
    else
      echo "- VCS: Non-Git workspace"
    fi

    echo "=== 1. PROJECT RULES ==="
    list_project_files | grep -E "(^|/)(AGENTS\.md|CLAUDE\.md|CODEX\.md|GEMINI\.md|CONTRIBUTING\.md|\.cursorrules|\.github/copilot-instructions\.md|README\.md)$" | head -n 25 || echo "(none)"

    echo "=== 2. DETECTED STACK & CAPABILITY SKILLS ==="
    manifests="$(find_manifests "$main_root" 3)"
    if [[ -n "$manifests" ]]; then
      while IFS= read -r mpath; do
        [[ -n "$mpath" ]] || continue
        rel_m="${mpath#"${main_root}"/}"
        echo "- ${rel_m}"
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

    for cap in ui_web ui_mobile e2e_web adr ship code_review; do
      cpath="$(run_json_helper capability "$cap" 2>/dev/null || true)"
      if [[ -n "$cpath" ]]; then
        echo "- Available framework capability [${cap}]: ${cpath}"
      fi
    done

    while IFS= read -r cap_dir; do
      [[ -n "$cap_dir" ]] || continue
      if [[ -x "${cap_dir}/scripts/pipeline-hook.sh" ]]; then
        "${cap_dir}/scripts/pipeline-hook.sh" inventory "$main_root" || true
      fi
    done < <(run_json_helper list-cap-dirs 2>/dev/null || true)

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

    explicit_skills=()
    pos_args=()
    if [[ "$stage" != "anti-tamper" ]]; then
      while [[ $# -gt 0 ]]; do
        case "$1" in
          --skill)
            [[ $# -ge 2 ]] || { echo "[HALT] Missing value after --skill" >&2; exit 1; }
            explicit_skills+=("$2"); shift 2 ;;
          --skill=*)
            explicit_skills+=("${1#--skill=}"); shift ;;
          --) shift; while [[ $# -gt 0 ]]; do pos_args+=("$1"); shift; done ;;
          *) pos_args+=("$1"); shift ;;
        esac
      done
    fi

    invoke_stage_hooks() {
      if (( ${#explicit_skills[@]} > 0 )); then
        run_attached_skill_hooks "$stage" "$pdir" "$main_root" "${explicit_skills[@]}"
      else
        run_attached_skill_hooks "$stage" "$pdir" "$main_root"
      fi
    }

    case "$stage" in
      spec)
        [[ -s "${pdir}/spec.md" ]] || { echo "[HALT] Missing or empty ${pdir}/spec.md" >&2; exit 1; }
        if grep -qE "^- \[ \]" "${pdir}/spec.md"; then
          echo "[HALT] Unresolved OPEN QUESTIONS (- [ ]) found in ${pdir}/spec.md" >&2
          exit 2
        fi
        req_skills="$(extract_meta_field "${pdir}/spec.md" "REQUIRED_SKILLS")"
        verify_skills="$(find_verify_skills "$main_root" || true)"
        if [[ -n "$verify_skills" && "$req_skills" != *"verify-"* ]]; then
          vlist="$(printf "%s" "$verify_skills" | tr '\n' ',' | sed 's/,$//; s/,/, /g')"
          echo "[WARN] Project verification skill(s) detected (${vlist}) but not listed in spec.md REQUIRED_SKILLS." >&2
        fi
        invoke_stage_hooks
        echo "[OK] spec.md verified for Gate 1"
        ;;
      brief)
        [[ -s "${pdir}/brief.md" ]] || { echo "[HALT] Missing or empty ${pdir}/brief.md" >&2; exit 1; }
        if grep -qE "^- \[ \]" "${pdir}/brief.md"; then
          echo "[HALT] Unresolved OPEN QUESTIONS (- [ ]) found in ${pdir}/brief.md" >&2
          exit 2
        fi
        invoke_stage_hooks
        echo "[OK] brief.md verified"
        ;;
      red)
        [[ -s "${pdir}/red-test-baseline.md" ]] || { echo "[HALT] Missing ${pdir}/red-test-baseline.md" >&2; exit 1; }
        head_line="$(extract_handoff_status "${pdir}/red-test-baseline.md")"
        [[ "$head_line" =~ ^STATUS:[[:space:]]*(RED_VERIFIED|RED_SKIPPED) ]] || {
          echo "[HALT] Invalid status in red-test-baseline.md: '$head_line'" >&2
          exit 1
        }
        invoke_stage_hooks
        echo "[OK] $head_line"
        ;;
      coder)
        [[ -s "${pdir}/changes.md" ]] || { echo "[HALT] Missing ${pdir}/changes.md" >&2; exit 1; }
        head_line="$(extract_handoff_status "${pdir}/changes.md")"
        [[ "$head_line" =~ ^STATUS:[[:space:]]*IMPLEMENTED ]] || {
          echo "[HALT] Invalid status in changes.md: '$head_line'" >&2
          exit 1
        }
        invoke_stage_hooks
        echo "[OK] $head_line"
        ;;
      tester-p2)
        [[ -s "${pdir}/test-results.md" ]] || { echo "[HALT] Missing ${pdir}/test-results.md" >&2; exit 1; }
        head_line="$(extract_handoff_status "${pdir}/test-results.md")"
        [[ "$head_line" =~ ^STATUS:[[:space:]]*(PASS|FAIL) ]] || {
          echo "[HALT] Invalid status in test-results.md: '$head_line'" >&2
          exit 1
        }
        invoke_stage_hooks
        echo "[OK] $head_line"
        ;;
      reviewer)
        [[ -s "${pdir}/review.md" ]] || { echo "[HALT] Missing ${pdir}/review.md" >&2; exit 1; }
        head_line="$(extract_handoff_status "${pdir}/review.md")"
        [[ "$head_line" =~ ^VERDICT:[[:space:]]*(SHIP|NEEDS[[:space:]]+WORK|BLOCK) ]] || {
          echo "[HALT] Invalid verdict in review.md: '$head_line'" >&2
          exit 1
        }
        invoke_stage_hooks
        echo "[OK] $head_line"
        ;;
      output)
        (( ${#pos_args[@]} > 0 )) || {
          echo "[HALT] Usage: verify-handoff <slug> output <relative-or-abs-file> [--skill <cap|path>]" >&2
          exit 1
        }
        rel_out="${pos_args[0]}"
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
          if grep -qE '(<integer >= 1>|<path/to/file:L10-L25>|<Concise summary|<command> ->|<Exact files/lines|<Verified observation>|<artifact/command/file:line>)' "$out_file"; then
            echo "[HALT] Anti-Empty-Pass rejected ${out_file}: contains unedited template placeholder" >&2
            exit 1
          fi
          evidence_body="$(awk '
            BEGIN { in_fm = 0 }
            NR == 1 && $0 == "---" { in_fm = 1; next }
            in_fm == 1 && $0 == "---" { in_fm = 0; next }
            in_fm == 1 { next }
            /^[[:space:]]*#/ { next }
            {
              line = $0
              gsub(/<!--[^>]*-->/, "", line)
              sub(/^[[:space:]]*[-*][[:space:]]*\*\*[^*]+:\*\*[[:space:]]*/, "", line)
              if (line ~ /[^[:space:]]/) print line
            }
          ' "$out_file")"
          if ! grep -qiE '(https?://|[A-Za-z0-9_./-]+:[0-9]+|L[0-9]+|```|exit [0-9]|[0-9]+[[:space:]]+(file|files|item|items|line|lines|check|checks|test|tests|passed|failed|matched))' <<< "$evidence_body"; then
            echo "[HALT] Anti-Empty-Pass rejected ${out_file}: missing verifiable evidence, citations, or check counts" >&2
            exit 1
          fi
        fi
        invoke_stage_hooks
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
        if (( ${#explicit_allow_commits[@]} > 0 )); then
          for allow_ref in "${explicit_allow_commits[@]}"; do
            allow_sha="$(git rev-parse --verify "${allow_ref}^{commit}" 2>/dev/null)" || {
              echo "[HALT] Cannot resolve --allow-commit SHA: ${allow_ref}" >&2; exit 1
            }
            allowed_commits+=("$allow_sha")
          done
        fi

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

  render-spec)
    slug="${1:?Usage: pipeline-helper.sh render-spec <slug> <stage-id> [--role <name|path>] [--template <name|path>] [--output <path>] [--input <path>]... [--skill <cap|path>]... [--constraint <text>]... [--note <text>]... [--out-spec <path>]}"
    stage_id="${2:?Usage: pipeline-helper.sh render-spec <slug> <stage-id> [options]}"
    shift 2 || true

    role_spec=""
    template_spec=""
    output_spec=""
    out_spec_path=""
    inputs=()
    skills_raw=()
    constraints=()
    notes=()

    while [[ $# -gt 0 ]]; do
      case "$1" in
        --role)
          [[ $# -ge 2 ]] || { echo "[HALT] Missing value after --role" >&2; exit 1; }
          role_spec="$2"; shift 2 ;;
        --role=*)
          role_spec="${1#--role=}"; shift ;;
        --template)
          [[ $# -ge 2 ]] || { echo "[HALT] Missing value after --template" >&2; exit 1; }
          template_spec="$2"; shift 2 ;;
        --template=*)
          template_spec="${1#--template=}"; shift ;;
        --output)
          [[ $# -ge 2 ]] || { echo "[HALT] Missing value after --output" >&2; exit 1; }
          output_spec="$2"; shift 2 ;;
        --output=*)
          output_spec="${1#--output=}"; shift ;;
        --input)
          [[ $# -ge 2 ]] || { echo "[HALT] Missing value after --input" >&2; exit 1; }
          inputs+=("$2"); shift 2 ;;
        --input=*)
          inputs+=("${1#--input=}"); shift ;;
        --skill)
          [[ $# -ge 2 ]] || { echo "[HALT] Missing value after --skill" >&2; exit 1; }
          skills_raw+=("$2"); shift 2 ;;
        --skill=*)
          skills_raw+=("${1#--skill=}"); shift ;;
        --constraint)
          [[ $# -ge 2 ]] || { echo "[HALT] Missing value after --constraint" >&2; exit 1; }
          constraints+=("$2"); shift 2 ;;
        --constraint=*)
          constraints+=("${1#--constraint=}"); shift ;;
        --note)
          [[ $# -ge 2 ]] || { echo "[HALT] Missing value after --note" >&2; exit 1; }
          notes+=("$2"); shift 2 ;;
        --note=*)
          notes+=("${1#--note=}"); shift ;;
        --out-spec)
          [[ $# -ge 2 ]] || { echo "[HALT] Missing value after --out-spec" >&2; exit 1; }
          out_spec_path="$2"; shift 2 ;;
        --out-spec=*)
          out_spec_path="${1#--out-spec=}"; shift ;;
        *)
          echo "[HALT] Unknown option for render-spec: $1" >&2
          exit 1 ;;
      esac
    done

    safe_stage="${stage_id//[^a-zA-Z0-9._-]/_}"
    if [[ -z "$safe_stage" || "$safe_stage" == "." || "$safe_stage" == ".." ]]; then
      echo "[HALT] Invalid stage-id for render-spec: ${stage_id}" >&2
      exit 1
    fi

    main_root="$(resolve_main_root)"
    pbase="$(resolve_pipeline_base "$main_root")"
    pdir="${pbase}/${slug}"
    mkdir -p "${pdir}/tasks" "${pdir}/outputs"

    role_file=""
    if [[ -n "$role_spec" ]]; then
      expanded_role="$(expand_tilde "$role_spec")"
      if [[ -f "$expanded_role" ]]; then
        role_file="$expanded_role"
      else
        custom_prompt="$(run_json_helper get "custom_roles.${role_spec}.prompt" "" 2>/dev/null || true)"
        custom_prompt="$(expand_tilde "$custom_prompt")"
        if [[ -n "$custom_prompt" && -f "$custom_prompt" ]]; then
          role_file="$custom_prompt"
        else
          role_file="$(run_json_helper resolve-pack-asset roles "$role_spec" 2>/dev/null || true)"
        fi
      fi
      if [[ -z "$role_file" || ! -f "$role_file" ]]; then
        echo "[HALT] Role file not found for --role '${role_spec}'" >&2
        exit 1
      fi
    fi

    template_file=""
    if [[ -n "$template_spec" ]]; then
      expanded_tpl="$(expand_tilde "$template_spec")"
      if [[ -f "$expanded_tpl" ]]; then
        template_file="$expanded_tpl"
      else
        template_file="$(run_json_helper resolve-pack-asset templates "$template_spec" 2>/dev/null || true)"
      fi
      if [[ -z "$template_file" || ! -f "$template_file" ]]; then
        echo "[HALT] Report template not found for --template '${template_spec}'" >&2
        exit 1
      fi
    fi

    resolved_output=""
    if [[ -n "$output_spec" ]]; then
      expanded_out="$(expand_tilde "$output_spec")"
      if [[ "$expanded_out" == /* ]]; then
        resolved_output="$expanded_out"
      else
        resolved_output="${pdir}/${expanded_out}"
      fi
    fi

    resolved_inputs=()
    if (( ${#inputs[@]} > 0 )); then
      for raw_in in "${inputs[@]}"; do
        IFS=',' read -r -a split_ins <<< "$raw_in"
        for item in "${split_ins[@]:-}"; do
          item="${item#"${item%%[![:space:]]*}"}"
          item="${item%"${item##*[![:space:]]}"}"
          [[ -n "$item" ]] || continue
          item_exp="$(expand_tilde "$item")"
          if [[ "$item_exp" == /* ]]; then
            resolved_inputs+=("$item_exp")
          elif [[ -e "${pdir}/${item_exp}" || "$item_exp" == outputs/* || "$item_exp" == tasks/* || "$item_exp" == spec.md || "$item_exp" == brief.md || "$item_exp" == changes.md || "$item_exp" == test-results.md || "$item_exp" == review.md || "$item_exp" == red-test-baseline.md ]]; then
            resolved_inputs+=("${pdir}/${item_exp}")
          else
            resolved_inputs+=("$item_exp")
          fi
        done
      done
    fi

    resolved_skills=()
    seen_skills=()
    if (( ${#skills_raw[@]} > 0 )); then
      for raw_sk in "${skills_raw[@]}"; do
        IFS=',' read -r -a split_sks <<< "$raw_sk"
        for item in "${split_sks[@]:-}"; do
          item="${item#"${item%%[![:space:]]*}"}"
          item="${item%"${item##*[![:space:]]}"}"
          [[ -n "$item" ]] || continue
          lower_item="$(printf "%s" "$item" | tr '[:upper:]' '[:lower:]')"
          [[ "$lower_item" == "none" ]] && continue
          item_exp="$(expand_tilde "$item")"
          sk_entry=""
          sk_key=""
          if [[ -f "$item_exp" ]]; then
            sk_key="$item_exp"
            hook_note=""
            if [[ -x "$(dirname "$item_exp")/scripts/pipeline-hook.sh" ]]; then
              hook_note="; helper: \`$(dirname "$item_exp")/scripts/pipeline-hook.sh\`"
            fi
            sk_entry="\`${item_exp}\` (read in full before substantive work${hook_note})"
          else
            cap_path="$(run_json_helper capability "$item" 2>/dev/null || true)"
            if [[ -n "$cap_path" && -f "$cap_path" ]]; then
              sk_key="$cap_path"
              hook_note=""
              if [[ -x "$(dirname "$cap_path")/scripts/pipeline-hook.sh" ]]; then
                hook_note="; helper: \`$(dirname "$cap_path")/scripts/pipeline-hook.sh\`"
              fi
              sk_entry="\`${cap_path}\` (resolved from \`${item}\`; read in full before substantive work${hook_note})"
            else
              sk_key="missing:${item}"
              sk_entry="\`${item}\` [OPTIONAL - NOT INSTALLED] (degrade gracefully using the stage and role contract below)"
            fi
          fi
          dup=0
          if (( ${#seen_skills[@]} > 0 )); then
            for prev in "${seen_skills[@]}"; do
              if [[ "$prev" == "$sk_key" ]]; then
                dup=1; break
              fi
            done
          fi
          if (( dup == 0 )); then
            seen_skills+=("$sk_key")
            resolved_skills+=("$sk_entry")
          fi
        done
      done
    fi

    if [[ -n "$out_spec_path" ]]; then
      out_spec_path="$(expand_tilde "$out_spec_path")"
      mkdir -p "$(dirname "$out_spec_path")"
    else
      out_spec_path="${pdir}/tasks/${safe_stage}-spec.md"
    fi

    {
      echo "# Compiled Worker Spec: ${stage_id}"
      echo ""
      echo "## Stage Dispatch Contract"
      echo "- **PIPELINE_DIR:** \`${pdir}\`"
      echo "- **HELPER:** \`${SCRIPT_DIR}/pipeline-helper.sh\`"
      echo "- **STAGE_ID:** \`${stage_id}\`"
      if [[ -n "$role_spec" ]]; then
        echo "- **ROLE:** \`${role_spec}\`"
      fi
      if [[ -n "$resolved_output" ]]; then
        echo "- **OUTPUT_DELIVERABLE_PATH:** \`${resolved_output}\`"
      fi
      if [[ -n "$template_file" ]]; then
        echo "- **REPORT_TEMPLATE:** \`${template_file}\` (inlined below)"
      fi
      echo ""
      echo "Run once at session start to bootstrap the worktree and load configuration:"
      echo '```bash'
      echo "HELPER=\"${SCRIPT_DIR}/pipeline-helper.sh\""
      echo "PIPELINE_SLUG=\"${slug}\""
      echo 'eval "$("$HELPER" resolve "${PIPELINE_SLUG}")"'
      echo 'eval "$("$HELPER" config-env)"'
      echo '```'

      if (( ${#constraints[@]} > 0 )); then
        echo ""
        echo "### Stage Constraints (Non-Negotiable)"
        for c in "${constraints[@]}"; do
          echo "- ${c}"
        done
      fi

      if (( ${#resolved_inputs[@]} > 0 )); then
        echo ""
        echo "### Inputs to Read"
        for inp in "${resolved_inputs[@]}"; do
          echo "- \`${inp}\`"
        done
      fi

      if (( ${#resolved_skills[@]} > 0 )); then
        echo ""
        echo "### Assigned Skills"
        for sk in "${resolved_skills[@]}"; do
          echo "- ${sk}"
        done
      fi

      if (( ${#notes[@]} > 0 )); then
        echo ""
        echo "### Stage Notes"
        for n in "${notes[@]}"; do
          echo "- ${n}"
        done
      fi

      if [[ -n "$role_file" ]]; then
        echo ""
        echo "---"
        echo ""
        cat "$role_file"
      fi

      if [[ -n "$template_file" ]]; then
        echo ""
        echo "---"
        echo ""
        if [[ -n "$resolved_output" ]]; then
          echo "## Required Output Report Template (Write to \`${resolved_output}\`)"
        else
          echo "## Required Output Report Template"
        fi
        echo ""
        echo "Use this exact frontmatter and section structure so \`verify-handoff\` passes cleanly:"
        echo ""
        if grep -q '```' "$template_file" 2>/dev/null; then
          echo '````markdown'
          cat "$template_file"
          echo '````'
        else
          echo '```markdown'
          cat "$template_file"
          echo '```'
        fi
      fi
    } > "$out_spec_path"

    printf "%s\n" "$out_spec_path"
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
  resolve-role <role> [--tier <n>]                         Export ROLE_PROFILE, AGENT, MODEL_ARGS, and ROLE_PROMPT for a role tier
  capability <name>                                        Resolve installed capability skill path (e.g. adr, ui_web, ship)
  discover [--json]                                        Discover skills across skill dirs & plugin caches, capabilities, and workflow packs
  list-workflows [--json]                                  List built-in and custom workflow pack playbooks
  doctor                                                   Validate config, runtime CLI, agent binaries, capabilities, and workflow packs
  init [--json] <feature-slug>                             Initialize pipeline workspace and configure git info/exclude
  resolve [--json] [feature-slug]                          Resolve paths & safely bootstrap child worktree
  bootstrap-worktree                                       Bootstrap untracked .env*, node_modules, uv/skills in child worktree
  inventory                                                Auto-detect repo base branch, PR provider, rules, stacks & capabilities
  verify-handoff <slug> <spec|brief|red|coder|tester-p2|reviewer|output|anti-tamper>
                                                           Verify handoffs (YAML frontmatter or legacy Line-1) & anti-tamper
  render-spec <slug> <stage-id> [options]                  Compile a self-contained worker spec (role + skills + constraints + report template)
  run-checks [all|test|typecheck|lint|build] [target_dir] [--cmd "<cmd>"]
                                                           Run scoped polyglot checks with isolated per-run logs
EOF
    ;;
esac
