#!/usr/bin/env bash
# Integration test suite for pipeline-helper.sh, profile precedence, and install.sh.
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

test_init_and_git_excludes() {
  local repo="${TMP_ROOT}/repo-init"
  init_sample_repo "$repo"

  local out
  out="$(cd "$repo" && "$HELPER" init feat-auth)"
  assert_contains "$out" "MAIN_ROOT=" "init prints MAIN_ROOT"
  assert_contains "$out" "PIPELINE_DIR=" "init prints PIPELINE_DIR"

  [[ -d "${repo}/.pipeline/feat-auth/screenshots" ]] || { echo "FAIL: screenshots dir missing" >&2; exit 1; }
  [[ -d "${repo}/.pipeline/feat-auth/outputs" ]] || { echo "FAIL: outputs dir missing" >&2; exit 1; }
  [[ -d "${repo}/.pipeline/feat-auth/tasks" ]] || { echo "FAIL: tasks dir missing" >&2; exit 1; }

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
  mkdir -p "${repo}/.venv/bin"
  echo "#!/bin/sh" > "${repo}/.venv/bin/python"
  mkdir -p "${repo}/.agents/skills/verify-app"
  echo "---" > "${repo}/.agents/skills/verify-app/SKILL.md"

  (cd "$repo" && eval "$("$HELPER" init feat-wt)")
  local wt="${TMP_ROOT}/repo-wt-child"
  git -C "$repo" worktree add -q -b feat/feat-wt "$wt"

  (
    cd "$wt"
    eval "$("$HELPER" resolve feat-wt)"
    assert_eq "$repo" "$MAIN_ROOT" "resolve MAIN_ROOT in child worktree"
    assert_eq "${repo}/.pipeline/feat-wt" "$PIPELINE_DIR" "resolve PIPELINE_DIR in child worktree"
  )

  [[ -f "${wt}/.env" && ! -L "${wt}/.env" ]] || { echo "FAIL: .env must be copied as real file" >&2; exit 1; }
  [[ ! -e "${wt}/.env.example" ]] || { echo "FAIL: untracked .env.example should not be copied" >&2; exit 1; }
  [[ -d "${wt}/node_modules/demo-pkg" && ! -L "${wt}/node_modules" ]] || { echo "FAIL: node_modules must be real dir, not symlink" >&2; exit 1; }
  [[ -d "${wt}/.venv/bin" && ! -L "${wt}/.venv" ]] || { echo "FAIL: .venv must be real dir, not symlink" >&2; exit 1; }
  [[ -f "${wt}/.agents/skills/verify-app/SKILL.md" && ! -L "${wt}/.agents" ]] || { echo "FAIL: .agents must be copied cleanly" >&2; exit 1; }

  local wt_status
  wt_status="$(git -C "$wt" status --short)"
  assert_eq "" "$wt_status" "child worktree git status must stay clean"

  # Verify ORCA_ORCH_BOOTSTRAP_DEPS=0 skips dependency copies
  local wt2="${TMP_ROOT}/repo-wt-child-nodeps"
  git -C "$repo" worktree add -q -b feat/feat-wt-nodeps "$wt2"
  (
    cd "$wt2"
    ORCA_ORCH_BOOTSTRAP_DEPS=0 "$HELPER" bootstrap-worktree >/dev/null
  )
  [[ ! -e "${wt2}/node_modules" ]] || { echo "FAIL: ORCA_ORCH_BOOTSTRAP_DEPS=0 should skip node_modules" >&2; exit 1; }
  [[ -f "${wt2}/.env" ]] || { echo "FAIL: ORCA_ORCH_BOOTSTRAP_DEPS=0 should still copy .env" >&2; exit 1; }
}

test_inventory_detection() {
  local repo="${TMP_ROOT}/repo-inv"
  init_sample_repo "$repo"

  cat > "${repo}/package.json" <<'EOF'
{"name":"mobile-app","dependencies":{"react-native":"0.76.0"}}
EOF
  mkdir -p "${repo}/src/components" "${repo}/src/services" "${repo}/.agents/skills/verify-mobile"
  echo "export const Btn = () => null;" > "${repo}/src/components/Btn.tsx"
  echo "export const api = () => {};" > "${repo}/src/services/api.ts"
  echo -e "---\nname: verify-mobile\ndescription: demo\n---" > "${repo}/.agents/skills/verify-mobile/SKILL.md"
  git -C "$repo" add package.json src/
  git -C "$repo" commit -q -m "feat: add mobile app files"

  local inv
  inv="$(cd "$repo" && "$HELPER" inventory)"
  assert_contains "$inv" "AGENTS.md" "inventory detects AGENTS.md"
  assert_contains "$inv" "rn-testing" "inventory recommends rn-testing for react-native"
  assert_contains "$inv" "verify-mobile/SKILL.md" "inventory detects project verify skill"
  assert_contains "$inv" "src/components/Btn.tsx" "inventory lists reusable components"
  assert_contains "$inv" "src/services/api.ts" "inventory lists existing services"
}

test_verify_handoff_and_anti_empty_pass() {
  local repo="${TMP_ROOT}/repo-handoff"
  init_sample_repo "$repo"
  (cd "$repo" && "$HELPER" init demo-task >/dev/null)
  local pdir="${repo}/.pipeline/demo-task"

  # Open questions in spec.md must halt with exit 2
  cat > "${pdir}/spec.md" <<'EOF'
# Spec
- **UI_IMPACT:** `true`
- **ADR_REQUIRED:** `false`
- [ ] Unresolved question
EOF
  set +e
  (cd "$repo" && "$HELPER" verify-handoff demo-task spec >/dev/null 2>&1)
  local rc=$?
  set -e
  assert_eq "2" "$rc" "spec with open questions must exit 2"

  sed -i 's/- \[ \] Unresolved question/NONE - Ready/' "${pdir}/spec.md"
  (cd "$repo" && "$HELPER" verify-handoff demo-task spec >/dev/null 2>&1)

  # UI_IMPACT=true requires at least one screenshot
  cat > "${pdir}/test-results.md" <<'EOF'
STATUS: PASS
TIMESTAMP: 2026-12-05T00:00:00Z
EOF
  if (cd "$repo" && "$HELPER" verify-handoff demo-task tester-p2 >/dev/null 2>&1); then
    echo "FAIL: tester-p2 should fail when UI_IMPACT=true and screenshots missing" >&2
    exit 1
  fi
  printf 'png-placeholder' > "${pdir}/screenshots/01-desktop.png"
  (cd "$repo" && "$HELPER" verify-handoff demo-task tester-p2 >/dev/null)

  # Anti-Empty-Pass rejects trivial / no-evidence output
  printf 'STATUS: DONE\nLine 2\n' > "${pdir}/outputs/bad.md"
  if (cd "$repo" && "$HELPER" verify-handoff demo-task output "outputs/bad.md" >/dev/null 2>&1); then
    echo "FAIL: trivial 2-line output must be rejected" >&2
    exit 1
  fi

  cat > "${pdir}/outputs/no-evidence.md" <<'EOF'
STATUS: DONE
TASK_ID: shard-1
## Summary
Completed everything cleanly.
EOF
  if (cd "$repo" && "$HELPER" verify-handoff demo-task output "outputs/no-evidence.md" >/dev/null 2>&1); then
    echo "FAIL: STATUS DONE without Evidence section must be rejected" >&2
    exit 1
  fi

  cat > "${pdir}/outputs/good.md" <<'EOF'
STATUS: DONE
TASK_ID: shard-1
## Summary
Analyzed auth module.
## Evidence & Verification Counts
- Files inspected: 4
EOF
  (cd "$repo" && "$HELPER" verify-handoff demo-task output "outputs/good.md" >/dev/null)
}

test_anti_tamper_enforcement() {
  local repo="${TMP_ROOT}/repo-tamper"
  init_sample_repo "$repo"
  (cd "$repo" && "$HELPER" init feat-tdd >/dev/null)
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
  printf 'STATUS: IMPLEMENTED\nCOMMIT: %s\n' "$coder_sha" > "${pdir}/changes.md"

  (cd "$repo" && "$HELPER" verify-handoff feat-tdd anti-tamper "$red_sha" tests/app.test.js >/dev/null)

  # Uncommitted edit to Phase 1 test must fail
  echo "// tampered" >> "${repo}/tests/app.test.js"
  if (cd "$repo" && "$HELPER" verify-handoff feat-tdd anti-tamper "$red_sha" tests/app.test.js >/dev/null 2>&1); then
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
  printf 'STATUS: PASS\nTEST_COMMIT: %s\n' "$test_sha" > "${pdir}/test-results.md"

  (cd "$repo" && "$HELPER" verify-handoff feat-tdd anti-tamper "$red_sha" tests/app.test.js >/dev/null)

  # If Coder later commits a change to tests/app.test.js, anti-tamper still catches it
  echo "// coder weakened test" >> "${repo}/tests/app.test.js"
  git -C "$repo" add tests/app.test.js
  git -C "$repo" commit -q -m "fix(feat-tdd): touch phase 1 test"
  if (cd "$repo" && "$HELPER" verify-handoff feat-tdd anti-tamper "$red_sha" tests/app.test.js >/dev/null 2>&1); then
    echo "FAIL: Coder commit altering Phase 1 test must fail anti-tamper" >&2
    exit 1
  fi
}

test_profile_precedence_and_bugfix() {
  local repo="${TMP_ROOT}/repo-prof"
  init_sample_repo "$repo"

  # Verify default profile and confirm ORCA_CODER_AGENT does NOT overwrite SDD_CODER_AGENT
  (
    cd "$repo"
    eval "$(ORCA_CODER_AGENT=claude ORCA_WORKER_MODEL_ARGS="" ORCA_ORCH_USER_CONFIG=/nonexistent "$HELPER" profiles --export)"
    assert_eq "claude" "$CODER_AGENT" "ORCA_CODER_AGENT overrides CODER_AGENT"
    assert_eq "codex" "$SDD_CODER_AGENT" "ORCA_CODER_AGENT must not clobber SDD_CODER_AGENT"
    assert_eq "" "$WORKER_MODEL_ARGS" "Empty ORCA_WORKER_MODEL_ARGS clears default model args"
  )

  # Verify repo .orca-orchestrator.env overrides user config, and env var overrides repo config
  local user_cfg="${TMP_ROOT}/user-profiles.env"
  cat > "$user_cfg" <<'EOF'
WORKER_AGENT="claude"
WORKER_MODEL_ARGS=""
REVIEWER_AGENT="claude"
EOF
  cat > "${repo}/.orca-orchestrator.env" <<'EOF'
REVIEWER_AGENT="cursor"
SDD_CODER_AGENT="claude"
EOF

  (
    cd "$repo"
    eval "$(ORCA_ORCH_USER_CONFIG="$user_cfg" ORCA_SDD_CODER_AGENT=opencode "$HELPER" profiles --export)"
    assert_eq "claude" "$WORKER_AGENT" "user config overrides built-in WORKER_AGENT"
    assert_eq "cursor" "$REVIEWER_AGENT" "repo config overrides user REVIEWER_AGENT"
    assert_eq "opencode" "$SDD_CODER_AGENT" "ORCA_SDD_CODER_AGENT overrides repo config"
  )
}

test_run_checks_and_doctor() {
  local repo="${TMP_ROOT}/repo-checks"
  init_sample_repo "$repo"
  cat > "${repo}/package.json" <<'EOF'
{
  "name": "pkg",
  "scripts": {
    "test": "node -e \"console.log('ok')\"",
    "lint": "node -e \"console.log('lint-ok')\""
  }
}
EOF
  local out
  out="$(cd "$repo" && "$HELPER" run-checks all)"
  assert_contains "$out" "[PASS] root:test" "run-checks executes package.json test"
  assert_contains "$out" "[PASS] root:lint" "run-checks executes package.json lint"

  local doc_out
  doc_out="$(cd "$repo" && "$HELPER" doctor)"
  assert_contains "$doc_out" "[OK] git:" "doctor verifies git"
}

test_installer_preserves_targets_and_presets() {
  local fake_home="${TMP_ROOT}/fake-home"
  local fake_proj="${TMP_ROOT}/fake-proj"
  mkdir -p "$fake_home" "$fake_proj"

  HOME="$fake_home" XDG_CONFIG_HOME="${fake_home}/.config" \
    "$INSTALLER" --target claude,codex --symlink --preset codex-claude >/dev/null

  [[ -L "${fake_home}/.claude/skills/orchestration" ]] || { echo "FAIL: claude symlink missing" >&2; exit 1; }
  [[ -L "${fake_home}/.codex/skills/pr-review" ]] || { echo "FAIL: codex pr-review symlink missing" >&2; exit 1; }
  [[ -f "${fake_home}/.config/orca-orchestrator/profiles.env" ]] || { echo "FAIL: preset file not written" >&2; exit 1; }
  grep -qF 'WORKER_AGENT="claude"' "${fake_home}/.config/orca-orchestrator/profiles.env" || {
    echo "FAIL: codex-claude preset contents mismatch" >&2
    exit 1
  }

  # Verify --local --orchestration-only skips companion skills
  (
    cd "$fake_proj"
    HOME="$fake_home" "$INSTALLER" --local --target universal --orchestration-only >/dev/null
  )
  [[ -f "${fake_proj}/.agents/skills/orchestration/SKILL.md" ]] || { echo "FAIL: local orchestration install missing" >&2; exit 1; }
  [[ ! -e "${fake_proj}/.agents/skills/pr-review" ]] || { echo "FAIL: --orchestration-only should skip pr-review" >&2; exit 1; }
}

run_test "init & git info/exclude" test_init_and_git_excludes
run_test "worktree bootstrap (no symlinks & opt-out)" test_worktree_bootstrap_no_symlinks
run_test "inventory detection" test_inventory_detection
run_test "verify-handoff & Anti-Empty-Pass" test_verify_handoff_and_anti_empty_pass
run_test "verify-handoff anti-tamper" test_anti_tamper_enforcement
run_test "profile precedence & ORCA_SDD_CODER_AGENT" test_profile_precedence_and_bugfix
run_test "run-checks & doctor" test_run_checks_and_doctor
run_test "installer targets, symlinks & presets" test_installer_preserves_targets_and_presets

echo ""
echo "ALL TESTS PASSED (${TESTS_PASSED}/${TESTS_RUN})"
