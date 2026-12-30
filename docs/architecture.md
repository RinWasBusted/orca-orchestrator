# Architecture & Harness Engineering Deep Dive

`orca-orchestrator` v4.0 treats multi-agent, multi-harness coding as a **deterministic, modular systems engineering problem**, not prompt magic (see [VISION.md](../VISION.md)).
Language models fail predictably when given unguarded autonomy: they skip exploration, write specifications blind, modify tests to make builds green, burn context re-reading huge files, poll status loops, or break worktrees with invalid symlinks.
Every component in this repository aims to separate **pure coordination & workflow mechanics** (`skills/orchestration/`), **user machine configuration** (`~/.config/orchestration/config.json`), **host harness adapters** (`adapters/`), **standalone domain skills** (`setup`, `adr`, `ui-verify`, `ship`, `pr-review`, `rn-testing`), and the **coordinator runtime backend** (`runtime.backend`, currently defaulting to Orca), backed by hard shell/git enforcement in [pipeline-helper.sh](../skills/orchestration/scripts/pipeline-helper.sh).

---

## 1. Modular Layer Separation

1. **Global User Config (`~/.config/orchestration/config.json`):**
   - Managed by the standalone [`setup`](../skills/setup/SKILL.md) skill and validated against [config.schema.json](../skills/orchestration/schemas/config.schema.json).
   - Stores harness identity (`wakeup_mode`, `adapter`), coordinator runtime settings (`backend: "orca"`, `cli_command: "auto"`), named `profiles` (agent + model args), per-role `fallback` chains, workflow defaults (`max_fix_rounds`, Gate 1/2 modes, `allow_coordinator_hotfix`), `capabilities` (supporting `"auto"`, skill names, or explicit paths resolved across sibling dirs, `skill_search_roots`, and native plugin caches), `workflow_packs`, optional `policy_overlays`, `custom_roles`, and `repo_overrides`.
   - Stored outside the skill install folder so skill upgrades never overwrite personal preferences.
2. **Workflow & Coordination Layer (`skills/orchestration/`):**
   - [SKILL.md](../skills/orchestration/SKILL.md) acts as a lean router loading **only** the matching workflow playbook:
     - `SDD_ENGINEERING` -> [sdd-engineering.md](../skills/orchestration/workflows/sdd-engineering.md)
     - `PARALLEL_FANOUT` -> [parallel-fanout.md](../skills/orchestration/workflows/parallel-fanout.md)
     - `PRODUCE_AND_VERIFY` -> [produce-verify.md](../skills/orchestration/workflows/produce-verify.md)
     - `CUSTOM_DAG` -> [custom-dag.md](../skills/orchestration/workflows/custom-dag.md)
   - Host harness quirks are isolated into [adapters/antigravity.md](../skills/orchestration/adapters/antigravity.md) and [adapters/generic.md](../skills/orchestration/adapters/generic.md).
3. **Standalone Domain Skills & Per-Skill Hooks (Composed via `capabilities`):**
   - [`setup`](../skills/setup/SKILL.md), [`adr`](../skills/adr/SKILL.md), [`ui-verify`](../skills/ui-verify/SKILL.md), [`ship`](../skills/ship/SKILL.md), [`pr-review`](../skills/pr-review/SKILL.md), and [`rn-testing`](../skills/rn-testing/SKILL.md) work standalone in single-agent sessions or get attached dynamically via `REQUIRED_SKILLS` / `render-spec --skill`.
   - Domain-specific detection and handoff enforcement (such as `adr` ADR discovery and `adr-draft.md` gates, `ui-verify`/`rn-testing` screenshot gates, and `ship` PR provider detection) live inside each skill's own self-contained `scripts/pipeline-hook.sh`, invoked dynamically by `inventory` and `verify-handoff` without polluting orchestration core.
   - Grouped into 3 zero-overlap installable packs in [`catalog.json`](../catalog.json) (`core` including `orchestration`, [`meta-orchestration`](../skills/meta-orchestration/SKILL.md) for 2-tier multi-phase epic delivery, and `setup`; `engineering`; `ui`), while keeping canonical skills under `skills/<name>/` for universal compatibility with `npx skills`, `install.sh --packs`, and native plugins.
   - Custom workflow playbooks can be placed in `.orchestration/workflows/`, dropped into `~/.config/orchestration/workflows/`, or registered via `workflow_packs` (including sibling `roles/` and `templates/` directories resolved by `render-spec`), and discovered via `pipeline-helper.sh list-workflows` without editing `skills/orchestration/SKILL.md`.
   - Missing optional capabilities degrade gracefully instead of failing.
4. **Coordinator Runtime Backend (`runtime.backend`, Currently `orca`):**
   - Today, [runtimes/orca.md](../skills/orchestration/runtimes/orca.md) (`RUNTIME_ADAPTER_FILE`) maps runtime dispatch verbs onto `$ORCA_BIN orchestration ...` so isolated worker CLIs and lifecycle wakeups work out of the box.
   - Per [VISION.md](../VISION.md), making the coordinator tool itself flexible and pluggable is a **later goal** after workflow authoring and multi-harness ergonomics are rock-solid.
   - Keep `render-spec`, `verify-handoff`, role contracts, and report templates independent of runtime CLI flags so future runtime adapters (native subagents, CLI/tmux runners, or custom coordinators) can plug in behind `runtime.backend` without rewriting workflows.

---

## 2. Core Harness Engineering Primitives

### 2.1 Earned Complexity Gate & Adaptive Pipeline Modes
Multi-agent orchestration multiplies token usage (4x to 15x compared to a single session).
Single-file or trivial tasks are rejected at the Complexity Gate and handled directly.
For qualifying engineering tasks, `SDD_ENGINEERING` right-sizes rigor across `FULL_SDD`, `FAST_DELIVERY`, `BUILD_AND_VERIFY`, and `REFACTOR`.

### 2.2 Adversarial Blind Red TDD & Git Ancestry `anti-tamper`
In `FULL_SDD`, Tester Phase 1 authors tests strictly from `spec.md` and typed contracts without reading implementation bodies, committing `RED_COMMIT`.
`pipeline-helper.sh verify-handoff <slug> anti-tamper` verifies:
1. `RED_COMMIT` is an ancestor of `HEAD` (prevents history rewrites).
2. No Coder commit between `RED_COMMIT..HEAD` modified any Phase 1 test file.
3. No uncommitted (`git diff` / `git diff --cached`) edits touch Phase 1 test files.
4. When Tester Phase 2 legitimately fixes a harness/false-positive bug in a separate `TEST_COMMIT`, `anti-tamper` auto-excludes `TEST_COMMIT` **only** when distinct from Coder's `COMMIT` and instructs Reviewer to inspect `git show <TEST_COMMIT>` statically.

### 2.3 Canonical Report Templates, `render-spec` Compilation & Anti-Empty-Pass
Every stage communicates via files inside `${PIPELINE_DIR}/` (`spec.md`, `red-test-baseline.md`, `changes.md`, `test-results.md`, `review.md`, `outputs/*.md`):
- All report schemas live in one single source of truth under `skills/orchestration/templates/` (`red-test-baseline-template.md`, `changes-template.md`, `test-results-template.md`, `review-template.md`, `output-template.md`, `critic-review-template.md`).
- `pipeline-helper.sh render-spec` compiles one self-contained `--spec-file` under `${PIPELINE_DIR}/tasks/<stage>-spec.md` combining stage constraints (`READ_ONLY`, `BLIND_RED`, `ANTI_TAMPER`, `WRITE_SCOPE`), inputs, dynamically resolved standalone skills (degrading gracefully on `--orchestration-only` installs), the thin built-in role contract, and the exact inlined report template so workers never suffer multi-file prompt amnesia.
- Supports both **YAML frontmatter** (`status: PASS`, `verdict: SHIP`) and legacy Line-1 headers.
- `verify-handoff spec` halts Gate 1 if any `- [ ]` Open Questions remain, and delegates skill-specific checks (such as `ADR_REQUIRED: true` requiring `adr-draft.md` via `adr`) to attached `scripts/pipeline-hook.sh` helpers.
- `verify-handoff tester-p2` delegates attached UI verification hooks (`ui-verify` / `rn-testing` `scripts/pipeline-hook.sh`) to enforce `.png` screenshots when `UI_IMPACT: true` unless `SCREENSHOTS_REQUIRED: false` is set.
- `verify-handoff output` rejects trivial `< 4`-line outputs, unedited template placeholders, or `DONE`/`APPROVED` reports lacking verifiable citations (`file:line`, URLs, command output, or counts) regardless of human language.

### 2.4 OS-Aware Worktree Hydration & Polyglot Auto-Detection
`bootstrap_worktree()` and `inventory` require zero per-repository configuration:
1. Uses Linux CoW reflinks (`cp --reflink=auto -a`) and macOS APFS clones (`cp -cRp`) so `node_modules` copies quickly without breaking Next.js/Turbopack/Metro symlink boundaries.
2. Uses `uv sync --offline --frozen` for Python projects instead of copying `.venv` with broken absolute shebangs, and invokes `MAIN_ROOT/.venv` read-only otherwise.
3. Protects `.git/info/exclude` without ever excluding files already tracked by Git (`git ls-files --error-unmatch`) and syncs untracked project skill directories (`.agents`, `.agent`, `.claude`, `.codex`) cleanly.
4. Auto-detects `BASE_BRANCH` via `origin/HEAD` (plus `PR_PROVIDER` via `ship`'s inventory hook and ADR/mobile hints via attached skill hooks), and runs scoped checks across 11 ecosystems (Node with script aliases, Python, Go, Rust, .NET/C#, Java/Kotlin, Ruby, PHP, Dart/Flutter, Swift, Elixir) with isolated per-run logs inside `${PIPELINE_DIR}/logs/`.

### 2.5 Config-Driven Quota Fallback & Capped Fix Loops
`pipeline-helper.sh resolve-role <role> [--tier <n>]` and `role-chain <role>` return the exact ordered primary + fallback tiers for any role (falling back cleanly to `coder`/`tester`/`worker` when specialized role keys are omitted).
On quota/rate-limit exhaustion (`429`, `usage limit`, `insufficient_quota`) before handoff creation, Coordinator stops the stalled dispatch, preserves `<worktree_handle>`, does not increment `fix_round`, and re-launches on the next configured tier.
Verification failures enter a capped fix loop (`MAX_FIX_ROUNDS` from config, default `2`), with `retest_e2e_required` short-circuiting minor fixes directly to incremental Reviewer Mode B.
