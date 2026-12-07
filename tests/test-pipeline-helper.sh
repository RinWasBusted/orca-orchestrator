#!/usr/bin/env bash
# Integration test suite for v4.0 pipeline-helper.sh, config.json resolution, and install.sh.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HELPER="${REPO_ROOT}/skills/orchestration/scripts/pipeline-helper.sh"
INSTALLER="${REPO_ROOT}/scripts/install.sh"

TMP_ROOT="$(mktemp -d)"
cleanup() {
  rm -rf "$TMP_ROOT"
}
trap cleanup EXIT

TESTS_RUN=0
TESTS_PASSED=0

assert_eq() {
  local expected="$1"
  local actual="$2"
  local msg="$3"
  if [[ "$expected" != "$actual" ]]; then
    echo "FAIL: ${msg} (expected='${expected}', actual='${actual}')" >&2
    exit 1
  fi
}

assert_contains() {
  local haystack="$1"
  local needle="$2"
  local msg="$3"
  if ! grep -qF "$needle" <<< "$haystack"; then
    echo "FAIL: ${msg} (missing '${needle}')" >&2
    exit 1
  fi
}

run_test() {
  local name="$1"
  shift
  TESTS_RUN=$((TESTS_RUN + 1))
  echo "-> ${name}"
  "$@"
  TESTS_PASSED=$((TESTS_PASSED + 1))
}

init_sample_repo() {
  local dir="$1"
  mkdir -p "$dir"
  git -C "$dir" init -q -b main
  git -C "$dir" config user.name "Test Runner"
  git -C "$dir" config user.email "test@example.com"
  echo "# Sample" > "${dir}/README.md"
  echo "# Rules" > "${dir}/AGENTS.md"
  git -C "$dir" add README.md AGENTS.md
  git -C "$dir" commit -q -m "chore: initial commit"
}

test_init_spaces_and_git_excludes() {
  local repo="${TMP_ROOT}/repo with spaces"
  init_sample_repo "$repo"

  (
    local MAIN_ROOT="" PIPELINE_DIR=""
    cd "$repo" || exit 1
    eval "$(ORCHESTRATION_CONFIG=/nonexistent "$HELPER" init feat-auth)"
    assert_eq "$repo" "$MAIN_ROOT" "init safely quotes MAIN_ROOT with spaces"
    assert_eq "${repo}/.pipeline/feat-auth" "$PIPELINE_DIR" "init safely quotes PIPELINE_DIR with spaces"
  )

  [[ -d "${repo}/.pipeline/feat-auth/screenshots" ]] || { echo "FAIL: screenshots dir missing" >&2; exit 1; }
  [[ -d "${repo}/.pipeline/feat-auth/outputs" ]] || { echo "FAIL: outputs dir missing" >&2; exit 1; }
  [[ -d "${repo}/.pipeline/feat-auth/tasks" ]] || { echo "FAIL: tasks dir missing" >&2; exit 1; }
  [[ -d "${repo}/.pipeline/feat-auth/logs" ]] || { echo "FAIL: logs dir missing" >&2; exit 1; }

  local status_out
  status_out="$(git -C "$repo" status --short)"
  assert_eq "" "$status_out" "git status must stay clean after init"

  local excl="${repo}/.git/info/exclude"
  grep -qxF ".pipeline/" "$excl" || { echo "FAIL: .pipeline/ missing from info/exclude" >&2; exit 1; }
  grep -qxF ".env.*" "$excl" || { echo "FAIL: .env.* missing from info/exclude" >&2; exit 1; }
}

test_worktree_bootstrap_no_symlinks() {
  local repo="${TMP_ROOT}/repo-wt"
  init_sample_repo "$repo"

  echo "SECRET_KEY=dev" > "${repo}/.env"
  echo "SECRET_KEY=" > "${repo}/.env.example"
  mkdir -p "${repo}/node_modules/demo-pkg"
  echo "module.exports = 1;" > "${repo}/node_modules/demo-pkg/index.js"
  mkdir -p "${repo}/.agents/skills/verify-app"
  echo "---" > "${repo}/.agents/skills/verify-app/SKILL.md"

  (cd "$repo" && eval "$(ORCHESTRATION_CONFIG=/nonexistent "$HELPER" init feat-wt)")
  local wt="${TMP_ROOT}/repo-wt-child"
  git -C "$repo" worktree add -q -b feat/feat-wt "$wt"

  (
    local MAIN_ROOT="" PIPELINE_DIR=""
    cd "$wt" || exit 1
    eval "$(ORCHESTRATION_CONFIG=/nonexistent "$HELPER" resolve feat-wt)"
    assert_eq "$repo" "$MAIN_ROOT" "resolve MAIN_ROOT in child worktree"
    assert_eq "${repo}/.pipeline/feat-wt" "$PIPELINE_DIR" "resolve PIPELINE_DIR in child worktree"
  )

  [[ -f "${wt}/.env" && ! -L "${wt}/.env" ]] || { echo "FAIL: .env must be copied as real file" >&2; exit 1; }
  [[ ! -e "${wt}/.env.example" ]] || { echo "FAIL: untracked .env.example should not be copied" >&2; exit 1; }
  [[ -d "${wt}/node_modules/demo-pkg" && ! -L "${wt}/node_modules" ]] || { echo "FAIL: node_modules must be real dir, not symlink" >&2; exit 1; }
  [[ -f "${wt}/.agents/skills/verify-app/SKILL.md" && ! -L "${wt}/.agents" ]] || { echo "FAIL: .agents must be copied cleanly" >&2; exit 1; }

  local wt_status
  wt_status="$(git -C "$wt" status --short)"
  assert_eq "" "$wt_status" "child worktree git status must stay clean"

  # Verify ORCA_ORCH_BOOTSTRAP_DEPS=0 skips dependency copies
  local wt2="${TMP_ROOT}/repo-wt-child-nodeps"
  git -C "$repo" worktree add -q -b feat/feat-wt-nodeps "$wt2"
  (
    cd "$wt2"
    ORCHESTRATION_CONFIG=/nonexistent ORCA_ORCH_BOOTSTRAP_DEPS=0 "$HELPER" bootstrap-worktree >/dev/null
  )
  [[ ! -e "${wt2}/node_modules" ]] || { echo "FAIL: ORCA_ORCH_BOOTSTRAP_DEPS=0 should skip node_modules" >&2; exit 1; }
  [[ -f "${wt2}/.env" ]] || { echo "FAIL: ORCA_ORCH_BOOTSTRAP_DEPS=0 should still copy .env" >&2; exit 1; }
}

test_inventory_and_polyglot_detection() {
  local repo="${TMP_ROOT}/repo-inv"
  init_sample_repo "$repo"
  git -C "$repo" remote add origin "git@github.com:example/demo.git"

  cat > "${repo}/package.json" <<'EOF'
{"name":"mobile-app","dependencies":{"react-native":"0.76.0"}}
EOF
  echo "<Project />" > "${repo}/Api.csproj"
  mkdir -p "${repo}/src/components" "${repo}/src/services" "${repo}/.agents/skills/verify-mobile"
  echo "export const Btn = () => null;" > "${repo}/src/components/Btn.tsx"
  echo "export const api = () => {};" > "${repo}/src/services/api.ts"
  printf -- "---\nname: verify-mobile\ndescription: demo\n---\n" > "${repo}/.agents/skills/verify-mobile/SKILL.md"
  git -C "$repo" add package.json Api.csproj src/
  git -C "$repo" commit -q -m "feat: add mobile app and dotnet files"

  local cfg="${TMP_ROOT}/inv-config.json"
  cat > "$cfg" <<EOF
{
  "version": 1,
  "harness": { "name": "generic", "wakeup_mode": "reactive", "adapter": "generic" },
  "runtime": { "backend": "orca", "cli_command": "auto" },
  "profiles": { "default": { "agent": "codex", "args": "" } },
  "roles": { "worker": { "profile": "default", "fallback": [] } },
  "capabilities": {
    "ui_mobile": "${REPO_ROOT}/skills/rn-testing/SKILL.md",
    "adr": "${REPO_ROOT}/skills/adr/SKILL.md"
  }
}
EOF

  local inv
  inv="$(cd "$repo" && ORCHESTRATION_CONFIG="$cfg" "$HELPER" inventory)"
  assert_contains "$inv" "BASE_BRANCH: main" "inventory detects base branch"
  assert_contains "$inv" "PR_PROVIDER: github" "inventory detects GitHub PR provider"
  assert_contains "$inv" "AGENTS.md" "inventory detects AGENTS.md"
  assert_contains "$inv" "rn-testing/SKILL.md" "inventory resolves ui_mobile capability for react-native"
  assert_contains "$inv" "Api.csproj" "inventory detects .NET manifest"
  assert_contains "$inv" "verify-mobile/SKILL.md" "inventory detects project verify skill"
  assert_contains "$inv" "src/components/Btn.tsx" "inventory lists reusable components"
  assert_contains "$inv" "src/services/api.ts" "inventory lists existing services"
}

test_verify_handoff_frontmatter_and_legacy() {
  local repo="${TMP_ROOT}/repo-handoff"
  init_sample_repo "$repo"
  (cd "$repo" && ORCHESTRATION_CONFIG=/nonexistent "$HELPER" init demo-task >/dev/null)
  local pdir="${repo}/.pipeline/demo-task"

  # Open questions in spec.md must halt with exit 2
  cat > "${pdir}/spec.md" <<'EOF'
# Spec
- **UI_IMPACT:** `true`
- **ADR_REQUIRED:** `false`
- [ ] Unresolved question
EOF
  set +e
  (cd "$repo" && ORCHESTRATION_CONFIG=/nonexistent "$HELPER" verify-handoff demo-task spec >/dev/null 2>&1)
  local rc=$?
  set -e
  assert_eq "2" "$rc" "spec with open questions must exit 2"

  sed -i.bak 's/- \[ \] Unresolved question/NONE - Ready/' "${pdir}/spec.md"
  rm -f "${pdir}/spec.md.bak"
  (cd "$repo" && ORCHESTRATION_CONFIG=/nonexistent "$HELPER" verify-handoff demo-task spec >/dev/null 2>&1)

  # YAML frontmatter coder handoff passes
  cat > "${pdir}/changes.md" <<'EOF'
---
status: IMPLEMENTED
commit: abc1234
---
## Changes
- Updated `src/app.ts:12`
EOF
  (cd "$repo" && ORCHESTRATION_CONFIG=/nonexistent "$HELPER" verify-handoff demo-task coder >/dev/null)

  # UI_IMPACT=true requires at least one screenshot by default
  cat > "${pdir}/test-results.md" <<'EOF'
---
status: PASS
timestamp: 2026-12-08T00:00:00Z
---
## Summary
All checks passed.
EOF
  if (cd "$repo" && ORCHESTRATION_CONFIG=/nonexistent "$HELPER" verify-handoff demo-task tester-p2 >/dev/null 2>&1); then
    echo "FAIL: tester-p2 should fail when UI_IMPACT=true and screenshots missing" >&2
    exit 1
  fi
  printf 'png-placeholder' > "${pdir}/screenshots/01-desktop.png"
  (cd "$repo" && ORCHESTRATION_CONFIG=/nonexistent "$HELPER" verify-handoff demo-task tester-p2 >/dev/null)

  # Anti-Empty-Pass rejects trivial / no-evidence output
  printf 'STATUS: DONE\nLine 2\n' > "${pdir}/outputs/bad.md"
  if (cd "$repo" && ORCHESTRATION_CONFIG=/nonexistent "$HELPER" verify-handoff demo-task output "outputs/bad.md" >/dev/null 2>&1); then
    echo "FAIL: trivial 2-line output must be rejected" >&2
    exit 1
  fi

  cat > "${pdir}/outputs/no-evidence.md" <<'EOF'
STATUS: DONE
TASK_ID: shard-1
## Summary
Completed everything cleanly.
EOF
  if (cd "$repo" && ORCHESTRATION_CONFIG=/nonexistent "$HELPER" verify-handoff demo-task output "outputs/no-evidence.md" >/dev/null 2>&1); then
    echo "FAIL: STATUS DONE without verifiable evidence must be rejected" >&2
    exit 1
  fi

  # Language-agnostic output with file:line citation passes
  cat > "${pdir}/outputs/good-i18n.md" <<'EOF'
---
status: DONE
---
## Ket qua
- Kiem tra `src/auth.ts:42`
- Khong co loi.
EOF
  (cd "$repo" && ORCHESTRATION_CONFIG=/nonexistent "$HELPER" verify-handoff demo-task output "outputs/good-i18n.md" >/dev/null)
}

test_anti_tamper_enforcement() {
  local repo="${TMP_ROOT}/repo-tamper"
  init_sample_repo "$repo"
  (cd "$repo" && ORCHESTRATION_CONFIG=/nonexistent "$HELPER" init feat-tdd >/dev/null)
  local pdir="${repo}/.pipeline/feat-tdd"

  mkdir -p "${repo}/src" "${repo}/tests"
  echo "exports.ok = () => false;" > "${repo}/src/app.js"
  git -C "$repo" add src/app.js
  git -C "$repo" commit -q -m "chore: add stub"

  # Phase 1 Blind Red commit
  echo "assert(ok() === true);" > "${repo}/tests/app.test.js"
  git -C "$repo" add tests/app.test.js
  git -C "$repo" commit -q -m "test(feat-tdd): red tests"
  local red_sha
  red_sha="$(git -C "$repo" rev-parse --short HEAD)"

  # Coder commit (touches only src/)
  echo "exports.ok = () => true;" > "${repo}/src/app.js"
  git -C "$repo" add src/app.js
  git -C "$repo" commit -q -m "feat(feat-tdd): implement"
  local coder_sha
  coder_sha="$(git -C "$repo" rev-parse --short HEAD)"
  printf -- "---\nstatus: IMPLEMENTED\ncommit: %s\n---\n" "$coder_sha" > "${pdir}/changes.md"

  (cd "$repo" && ORCHESTRATION_CONFIG=/nonexistent "$HELPER" verify-handoff feat-tdd anti-tamper "$red_sha" tests/app.test.js >/dev/null)

  # Uncommitted edit to Phase 1 test must fail
  echo "// tampered" >> "${repo}/tests/app.test.js"
  if (cd "$repo" && ORCHESTRATION_CONFIG=/nonexistent "$HELPER" verify-handoff feat-tdd anti-tamper "$red_sha" tests/app.test.js >/dev/null 2>&1); then
    echo "FAIL: uncommitted test modification must trigger anti-tamper" >&2
    exit 1
  fi
  git -C "$repo" checkout -- tests/app.test.js

  # Tester Phase 2 TEST_COMMIT is excluded when distinct from Coder's COMMIT
  echo "// phase 2 test fix" >> "${repo}/tests/app.test.js"
  git -C "$repo" add tests/app.test.js
  git -C "$repo" commit -q -m "test(feat-tdd): fix harness selector"
  local test_sha
  test_sha="$(git -C "$repo" rev-parse --short HEAD)"
  printf -- "---\nstatus: PASS\ntest_commit: %s\n---\n" "$test_sha" > "${pdir}/test-results.md"

  (cd "$repo" && ORCHESTRATION_CONFIG=/nonexistent "$HELPER" verify-handoff feat-tdd anti-tamper "$red_sha" tests/app.test.js >/dev/null)

  # If Coder later commits a change to tests/app.test.js, anti-tamper still catches it
  echo "// coder weakened test" >> "${repo}/tests/app.test.js"
  git -C "$repo" add tests/app.test.js
  git -C "$repo" commit -q -m "fix(feat-tdd): touch phase 1 test"
  if (cd "$repo" && ORCHESTRATION_CONFIG=/nonexistent "$HELPER" verify-handoff feat-tdd anti-tamper "$red_sha" tests/app.test.js >/dev/null 2>&1); then
    echo "FAIL: Coder commit altering Phase 1 test must fail anti-tamper" >&2
    exit 1
  fi
}

test_config_json_and_role_chains() {
  local cfg="${TMP_ROOT}/config.json"
  cat > "$cfg" <<EOF
{
  "version": 1,
  "harness": {
    "name": "claude-code",
    "wakeup_mode": "poll",
    "poll_interval_sec": 20,
    "adapter": "generic"
  },
  "runtime": { "backend": "orca", "cli_command": "auto" },
  "pipeline": { "root": ".pipeline" },
  "profiles": {
    "p_codex": { "agent": "codex", "args": "" },
    "p_claude": { "agent": "claude", "args": "--effort high" }
  },
  "roles": {
    "sdd_coder": { "profile": "p_codex", "fallback": ["p_claude"] },
    "reviewer": { "profile": "p_claude", "fallback": ["p_codex"] }
  },
  "workflow": {
    "default_sdd_mode": "FAST_DELIVERY",
    "max_fix_rounds": 3,
    "gates": { "gate1": "auto_if_no_open_questions", "gate2": "require_approval" },
    "allow_coordinator_hotfix": true
  },
  "capabilities": {
    "adr": "${REPO_ROOT}/skills/adr/SKILL.md",
    "ship": "${REPO_ROOT}/skills/ship/SKILL.md"
  }
}
EOF

  (
    local CONFIG_MISSING="" WAKEUP_MODE="" MAX_FIX_ROUNDS="" ALLOW_COORDINATOR_HOTFIX=""
    local SDD_CODER_AGENT="" REVIEWER_AGENT="" REVIEWER_MODEL_ARGS="" CAP_ADR=""
    eval "$(ORCHESTRATION_CONFIG="$cfg" "$HELPER" config-env)"
    assert_eq "0" "$CONFIG_MISSING" "config-env detects existing config"
    assert_eq "poll" "$WAKEUP_MODE" "config-env loads wakeup_mode"
    assert_eq "3" "$MAX_FIX_ROUNDS" "config-env loads max_fix_rounds"
    assert_eq "true" "$ALLOW_COORDINATOR_HOTFIX" "config-env loads allow_coordinator_hotfix"
    assert_eq "codex" "$SDD_CODER_AGENT" "config-env loads sdd_coder primary agent"
    assert_eq "claude" "$REVIEWER_AGENT" "config-env loads reviewer primary agent"
    assert_eq "--effort high" "$REVIEWER_MODEL_ARGS" "config-env loads reviewer model args"
    assert_eq "${REPO_ROOT}/skills/adr/SKILL.md" "$CAP_ADR" "config-env resolves CAP_ADR"
  )

  local chain
  chain="$(ORCHESTRATION_CONFIG="$cfg" "$HELPER" role-chain sdd_coder)"
  assert_contains "$chain" "p_codex|codex|" "role-chain includes primary tier"
  assert_contains "$chain" "p_claude|claude|--effort high" "role-chain includes fallback tier"

  # Missing config degrades gracefully
  (
    local CONFIG_MISSING="" MAX_FIX_ROUNDS=""
    eval "$(ORCHESTRATION_CONFIG=/nonexistent "$HELPER" config-env)"
    assert_eq "1" "$CONFIG_MISSING" "missing config sets CONFIG_MISSING=1"
    assert_eq "2" "$MAX_FIX_ROUNDS" "missing config falls back to default max_fix_rounds"
  )
}

test_run_checks_aliases_and_doctor() {
  local repo="${TMP_ROOT}/repo-checks"
  init_sample_repo "$repo"
  cat > "${repo}/package.json" <<'EOF'
{
  "name": "pkg",
  "scripts": {
    "test": "node -e \"console.log('ok')\"",
    "type-check": "node -e \"console.log('tc-ok')\"",
    "lint": "node -e \"console.log('lint-ok')\""
  }
}
EOF
  local out
  out="$(cd "$repo" && ORCHESTRATION_CONFIG=/nonexistent "$HELPER" run-checks all)"
  assert_contains "$out" "[PASS] root:test" "run-checks executes package.json test"
  assert_contains "$out" "[PASS] root:type-check" "run-checks resolves type-check alias"
  assert_contains "$out" "[PASS] root:lint" "run-checks executes package.json lint"

  local doc_out
  doc_out="$(cd "$repo" && ORCHESTRATION_CONFIG=/nonexistent "$HELPER" doctor)"
  assert_contains "$doc_out" "[OK] git:" "doctor verifies git"
}

test_installer_modular_skills() {
  local fake_home="${TMP_ROOT}/fake-home"
  local fake_proj="${TMP_ROOT}/fake-proj"
  mkdir -p "$fake_home" "$fake_proj"

  HOME="$fake_home" XDG_CONFIG_HOME="${fake_home}/.config" \
    "$INSTALLER" --target claude,codex --symlink >/dev/null

  [[ -L "${fake_home}/.claude/skills/orchestration" ]] || { echo "FAIL: claude orchestration symlink missing" >&2; exit 1; }
  [[ -L "${fake_home}/.claude/skills/setup" ]] || { echo "FAIL: claude setup symlink missing" >&2; exit 1; }
  [[ -L "${fake_home}/.claude/skills/adr" ]] || { echo "FAIL: claude adr symlink missing" >&2; exit 1; }
  [[ -L "${fake_home}/.claude/skills/ui-verify" ]] || { echo "FAIL: claude ui-verify symlink missing" >&2; exit 1; }
  [[ -L "${fake_home}/.claude/skills/ship" ]] || { echo "FAIL: claude ship symlink missing" >&2; exit 1; }
  [[ -L "${fake_home}/.codex/skills/pr-review" ]] || { echo "FAIL: codex pr-review symlink missing" >&2; exit 1; }

  # Verify --local --orchestration-only skips sibling skills
  (
    cd "$fake_proj"
    HOME="$fake_home" "$INSTALLER" --local --target universal --orchestration-only >/dev/null
  )
  [[ -f "${fake_proj}/.agents/skills/orchestration/SKILL.md" ]] || { echo "FAIL: local orchestration install missing" >&2; exit 1; }
  [[ ! -e "${fake_proj}/.agents/skills/setup" ]] || { echo "FAIL: --orchestration-only should skip setup" >&2; exit 1; }

  # Verify --packs core installs only orchestration + setup
  local pack_home="${TMP_ROOT}/pack-home"
  mkdir -p "$pack_home"
  HOME="$pack_home" "$INSTALLER" --target universal --packs core >/dev/null
  [[ -f "${pack_home}/.agents/skills/orchestration/SKILL.md" ]] || { echo "FAIL: --packs core missing orchestration" >&2; exit 1; }
  [[ -f "${pack_home}/.agents/skills/setup/SKILL.md" ]] || { echo "FAIL: --packs core missing setup" >&2; exit 1; }
  [[ ! -e "${pack_home}/.agents/skills/adr" ]] || { echo "FAIL: --packs core should not install engineering pack" >&2; exit 1; }
  [[ ! -e "${pack_home}/.agents/skills/ui-verify" ]] || { echo "FAIL: --packs core should not install ui pack" >&2; exit 1; }

  # Verify --packs engineering installs adr + ship + pr-review without ui
  HOME="$pack_home" "$INSTALLER" --target universal --packs engineering >/dev/null
  [[ -f "${pack_home}/.agents/skills/adr/SKILL.md" ]] || { echo "FAIL: --packs engineering missing adr" >&2; exit 1; }
  [[ -f "${pack_home}/.agents/skills/ship/SKILL.md" ]] || { echo "FAIL: --packs engineering missing ship" >&2; exit 1; }
  [[ -f "${pack_home}/.agents/skills/pr-review/SKILL.md" ]] || { echo "FAIL: --packs engineering missing pr-review" >&2; exit 1; }
  [[ ! -e "${pack_home}/.agents/skills/rn-testing" ]] || { echo "FAIL: --packs engineering should not install rn-testing" >&2; exit 1; }

  # Verify invalid pack fails cleanly
  if HOME="$pack_home" "$INSTALLER" --target universal --packs invalid-pack >/dev/null 2>&1; then
    echo "FAIL: invalid --packs value must fail" >&2
    exit 1
  fi
}

test_plugin_aware_capability_discovery() {
  local fake_home="${TMP_ROOT}/plug-home"
  local isolated_skill="${TMP_ROOT}/isolated-core/orchestration"
  mkdir -p "${isolated_skill}/scripts" "${isolated_skill}/adapters" "${isolated_skill}/workflows"
  cp "$HELPER" "${isolated_skill}/scripts/pipeline-helper.sh"
  chmod +x "${isolated_skill}/scripts/pipeline-helper.sh"
  cp "${REPO_ROOT}/skills/orchestration/adapters/generic.md" "${isolated_skill}/adapters/generic.md"
  cp "${REPO_ROOT}/skills/orchestration/workflows/sdd-engineering.md" "${isolated_skill}/workflows/sdd-engineering.md"
  local iso_helper="${isolated_skill}/scripts/pipeline-helper.sh"

  # Simulate versioned Claude plugin cache (4.0.0 and 4.1.0 -> 4.1.0 must win) and Antigravity plugin dir
  mkdir -p \
    "${fake_home}/.claude/plugins/cache/rinwasbusted/orca-engineering/4.0.0/skills/adr" \
    "${fake_home}/.claude/plugins/cache/rinwasbusted/orca-engineering/4.1.0/skills/adr" \
    "${fake_home}/.gemini/config/plugins/orca-ui/skills/ui-verify" \
    "${fake_home}/.agents/skills/ship"
  printf -- "---\nname: adr\ndescription: v4.0\n---\n" > "${fake_home}/.claude/plugins/cache/rinwasbusted/orca-engineering/4.0.0/skills/adr/SKILL.md"
  printf -- "---\nname: adr\ndescription: v4.1\n---\n" > "${fake_home}/.claude/plugins/cache/rinwasbusted/orca-engineering/4.1.0/skills/adr/SKILL.md"
  printf -- "---\nname: ui-verify\ndescription: agy plugin\n---\n" > "${fake_home}/.gemini/config/plugins/orca-ui/skills/ui-verify/SKILL.md"
  printf -- "---\nname: ship\ndescription: flat skill\n---\n" > "${fake_home}/.agents/skills/ship/SKILL.md"

  local cfg_dir="${fake_home}/.config/orchestration"
  mkdir -p "$cfg_dir"
  local cfg="${cfg_dir}/config.json"
  cat > "$cfg" <<EOF
{
  "version": 1,
  "harness": { "name": "generic", "wakeup_mode": "reactive", "adapter": "generic" },
  "runtime": { "backend": "orca", "cli_command": "auto" },
  "profiles": { "default": { "agent": "codex", "args": "" } },
  "roles": { "worker": { "profile": "default", "fallback": [] } },
  "capabilities": {
    "adr": "${fake_home}/.claude/plugins/cache/rinwasbusted/orca-engineering/3.9.0/skills/adr/SKILL.md",
    "ui_web": "ui-verify",
    "ship": null
  }
}
EOF

  local expected_adr="${fake_home}/.claude/plugins/cache/rinwasbusted/orca-engineering/4.1.0/skills/adr/SKILL.md"
  local expected_ui="${fake_home}/.gemini/config/plugins/orca-ui/skills/ui-verify/SKILL.md"

  local rt
  for rt in node python3; do
    command -v "$rt" >/dev/null 2>&1 || continue
    (
      local CAP_ADR="" CAP_UI_WEB="" CAP_SHIP=""
      eval "$(HOME="$fake_home" ORCHESTRATION_CONFIG="$cfg" ORCA_JSON_RUNTIME="$rt" "$iso_helper" config-env)"
      assert_eq "$expected_adr" "$CAP_ADR" "${rt}: stale plugin path falls back dynamically to newest cached version"
      assert_eq "$expected_ui" "$CAP_UI_WEB" "${rt}: bare skill name resolves from Antigravity plugin dir"
      assert_eq "" "$CAP_SHIP" "${rt}: explicit null capability remains disabled"
    )

    local disc_out
    disc_out="$(HOME="$fake_home" ORCHESTRATION_CONFIG="$cfg" ORCA_JSON_RUNTIME="$rt" "$iso_helper" discover)"
    assert_contains "$disc_out" "CAP:adr=${expected_adr} (stale-fallback)" "${rt}: discover reports stale-fallback for upgraded plugin"
    assert_contains "$disc_out" "CAP:ui_web=${expected_ui} (skill-name)" "${rt}: discover reports skill-name resolution"
    assert_contains "$disc_out" "CAP:ship=MISSING (disabled)" "${rt}: discover reports disabled capability"

    local doc_out
    doc_out="$(HOME="$fake_home" ORCHESTRATION_CONFIG="$cfg" ORCA_JSON_RUNTIME="$rt" "$iso_helper" doctor)"
    assert_contains "$doc_out" "resolved dynamically -> ${expected_adr}" "${rt}: doctor warns and reports dynamic fallback for stale path"
    assert_contains "$doc_out" "Capability 'ui_web' (skill-name) -> ${expected_ui}" "${rt}: doctor confirms skill-name capability"
  done
}

test_pluggable_workflow_packs() {
  local fake_home="${TMP_ROOT}/wf-home"
  local cfg_dir="${fake_home}/.config/orchestration"
  local drop_in="${cfg_dir}/workflows"
  local pack_dir="${TMP_ROOT}/ext-pack"
  mkdir -p "$drop_in" "${pack_dir}/workflows"

  cat > "${drop_in}/incident-response.md" <<'EOF'
---
mode: INCIDENT_RESPONSE
workspace_default: current
summary: Triage production alerts and draft postmortem
---
# Incident Response
EOF

  cat > "${pack_dir}/workflows/release-audit.md" <<'EOF'
---
mode: RELEASE_AUDIT
workspace_default: new-child
summary: Pre-release security and changelog audit
---
# Release Audit
EOF

  local cfg="${cfg_dir}/config.json"
  cat > "$cfg" <<EOF
{
  "version": 1,
  "harness": { "name": "generic", "wakeup_mode": "reactive", "adapter": "generic" },
  "runtime": { "backend": "orca", "cli_command": "auto" },
  "profiles": { "default": { "agent": "codex", "args": "" } },
  "roles": { "worker": { "profile": "default", "fallback": [] } },
  "workflow_packs": ["${pack_dir}"]
}
EOF

  local rt
  for rt in node python3; do
    command -v "$rt" >/dev/null 2>&1 || continue
    local wf_out
    wf_out="$(HOME="$fake_home" ORCHESTRATION_CONFIG="$cfg" ORCA_JSON_RUNTIME="$rt" "$HELPER" list-workflows)"
    assert_contains "$wf_out" "SDD_ENGINEERING" "${rt}: list-workflows includes builtin SDD_ENGINEERING"
    assert_contains "$wf_out" "INCIDENT_RESPONSE" "${rt}: list-workflows auto-discovers ~/.config/orchestration/workflows"
    assert_contains "$wf_out" "RELEASE_AUDIT" "${rt}: list-workflows discovers configured workflow_packs"

    (
      local EXTRA_WORKFLOWS="" WORKFLOW_PACKS=""
      eval "$(HOME="$fake_home" ORCHESTRATION_CONFIG="$cfg" ORCA_JSON_RUNTIME="$rt" "$HELPER" config-env)"
      assert_contains "$EXTRA_WORKFLOWS" "INCIDENT_RESPONSE=${drop_in}/incident-response.md" "${rt}: config-env exports drop-in workflow"
      assert_contains "$EXTRA_WORKFLOWS" "RELEASE_AUDIT=${pack_dir}/workflows/release-audit.md" "${rt}: config-env exports pack workflow"
      assert_contains "$WORKFLOW_PACKS" "$pack_dir" "${rt}: config-env exports WORKFLOW_PACKS"
    )
  done
}

test_render_spec_and_templates() {
  local repo="${TMP_ROOT}/repo-render"
  init_sample_repo "$repo"
  (cd "$repo" && ORCHESTRATION_CONFIG=/nonexistent "$HELPER" init feat-render >/dev/null)

  local custom_role_file="${TMP_ROOT}/custom-auditor.md"
  cat > "$custom_role_file" <<'EOF'
# Custom Role: Security Auditor
Inspect auth boundaries and token validation.
EOF

  local cfg="${TMP_ROOT}/render-config.json"
  cat > "$cfg" <<EOF
{
  "version": 1,
  "harness": { "name": "generic", "wakeup_mode": "reactive", "adapter": "generic" },
  "runtime": { "backend": "orca", "cli_command": "auto" },
  "profiles": { "default": { "agent": "codex", "args": "" } },
  "roles": { "reviewer": { "profile": "default", "fallback": [] } },
  "capabilities": {
    "code_review": "${REPO_ROOT}/skills/pr-review/SKILL.md",
    "ui_web": null
  },
  "custom_roles": {
    "sec_auditor": { "prompt": "${custom_role_file}", "profile": "default", "fallback": [] }
  }
}
EOF

  # 1. Built-in role + resolved capability + missing optional skill + canonical report template
  local spec_path
  spec_path="$(cd "$repo" && ORCHESTRATION_CONFIG="$cfg" "$HELPER" render-spec feat-render reviewer \
    --role reviewer \
    --template review \
    --input "spec.md,changes.md" \
    --output "review.md" \
    --skill "code_review,nonexistent-optional-skill" \
    --constraint "READ_ONLY: never modify repo files" \
    --note "Round 1 full audit")"

  assert_eq "${repo}/.pipeline/feat-render/tasks/reviewer-spec.md" "$spec_path" "render-spec writes to tasks/<stage>-spec.md"
  [[ -s "$spec_path" ]] || { echo "FAIL: compiled spec file missing" >&2; exit 1; }

  local spec_content
  spec_content="$(cat "$spec_path")"
  assert_contains "$spec_content" "READ_ONLY: never modify repo files" "render-spec includes stage constraints"
  assert_contains "$spec_content" "${repo}/.pipeline/feat-render/spec.md" "render-spec resolves relative pipeline inputs"
  assert_contains "$spec_content" "${repo}/.pipeline/feat-render/changes.md" "render-spec splits comma-separated inputs"
  assert_contains "$spec_content" "${repo}/.pipeline/feat-render/review.md" "render-spec resolves relative output path"
  assert_contains "$spec_content" "${REPO_ROOT}/skills/pr-review/SKILL.md" "render-spec resolves installed capability skill"
  assert_contains "$spec_content" "[OPTIONAL - NOT INSTALLED]" "render-spec degrades gracefully on missing optional skill"
  assert_contains "$spec_content" "Four-Pillar Orchestration Audit Rubric" "render-spec inlines built-in role contract"
  assert_contains "$spec_content" "verdict: SHIP | NEEDS WORK | BLOCK" "render-spec inlines canonical review template"
  assert_contains "$spec_content" "Round 1 full audit" "render-spec includes stage notes"

  # 2. Custom role prompt lookup + output template
  local custom_spec
  custom_spec="$(cd "$repo" && ORCHESTRATION_CONFIG="$cfg" "$HELPER" render-spec feat-render sec-audit \
    --role sec_auditor \
    --template output \
    --output "outputs/sec-audit.md")"
  local custom_content
  custom_content="$(cat "$custom_spec")"
  assert_contains "$custom_content" "Custom Role: Security Auditor" "render-spec resolves custom_roles prompt from config"
  assert_contains "$custom_content" "status: DONE | BLOCKED | FAILED" "render-spec inlines output template"

  # 3. Missing role or template must fail cleanly
  if (cd "$repo" && ORCHESTRATION_CONFIG="$cfg" "$HELPER" render-spec feat-render bad --role no-such-role >/dev/null 2>&1); then
    echo "FAIL: render-spec must reject unknown --role" >&2
    exit 1
  fi
  if (cd "$repo" && ORCHESTRATION_CONFIG="$cfg" "$HELPER" render-spec feat-render bad --template no-such-template >/dev/null 2>&1); then
    echo "FAIL: render-spec must reject unknown --template" >&2
    exit 1
  fi

  # 4. Verify all 6 canonical report templates exist
  local tpl
  for tpl in red-test-baseline changes test-results review output critic-review; do
    [[ -s "${REPO_ROOT}/skills/orchestration/templates/${tpl}-template.md" ]] || {
      echo "FAIL: missing canonical template ${tpl}-template.md" >&2
      exit 1
    }
  done
}

run_test "init (spaces in path) & git info/exclude" test_init_spaces_and_git_excludes
run_test "worktree bootstrap (no symlinks & opt-out)" test_worktree_bootstrap_no_symlinks
run_test "inventory & polyglot/capability detection" test_inventory_and_polyglot_detection
run_test "verify-handoff (YAML frontmatter, legacy & i18n)" test_verify_handoff_frontmatter_and_legacy
run_test "verify-handoff anti-tamper" test_anti_tamper_enforcement
run_test "config.json, role-chain & missing-config fallback" test_config_json_and_role_chains
run_test "run-checks (script aliases) & doctor" test_run_checks_aliases_and_doctor
run_test "installer modular skills, packs & symlinks" test_installer_modular_skills
run_test "plugin-aware capability discovery & stale fallback (node + python3)" test_plugin_aware_capability_discovery
run_test "pluggable workflow packs & drop-in discovery (node + python3)" test_pluggable_workflow_packs
run_test "render-spec compilation & canonical report templates" test_render_spec_and_templates

echo ""
echo "ALL TESTS PASSED (${TESTS_PASSED}/${TESTS_RUN})"
