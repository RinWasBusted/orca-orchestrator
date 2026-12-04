# orca-orchestrator

A full software-engineering harness built on top of **Orca's multi-CLI runtime**.

Most agent orchestrators force a bad trade-off: either lock your workflow inside a single vendor harness (Claude Code-only subagents or Antigravity `/swarm`), or use Orca's built-in `orchestration` skill as a bare CLI wrapper with no SDLC discipline, no spec grounding, and no verification gates.
**`orca-orchestrator` leverages Orca's cross-agent, worktree-isolated runtime while replacing its minimal default skill with an end-to-end engineering workflow** (`Planner -> Blind Red Tester -> Coder -> Independent Verifier -> Read-Only Auditor`).

![Orca Multi-Agent Orchestrator coordinating Antigravity, Claude, and Codex workers across isolated Git worktrees through a Planner -> Red Tester -> Coder -> Tester -> Reviewer pipeline with human verification gates](docs/assets/orca-orchestrator-hero.png)

*Coordinating heterogeneous AI CLI workers (`Antigravity`, `Claude`, `Codex`) across isolated Git worktrees through a deterministic `PLANNER (Human Gate 1) -> RED TESTER -> CODER -> TESTER -> REVIEWER (Human Verify)` harness on top of Orca.*

---

## Why Replace Orca's Default `orchestration` Skill (and Avoid Single-Harness Lock-In)?

Orca solves the hardest runtime problems: launching heterogeneous coding CLIs (`codex`, `claude`, `antigravity`, `cursor`, `opencode`) in isolated worktrees with reactive `worker_done` wakeups.
However, **Orca's built-in `orchestration` skill only teaches low-level CLI verbs** (`worker-start`, `send`, `task-create`, `gate-create`, `worker-release`) and leaves every software engineering failure mode unsolved:

### Weaknesses of Orca's Default `orchestration` Skill
1. **No SDLC Workflow or Role Separation:** It provides raw `worker-start --spec` primitives without a structured engineering lifecycle, role boundaries, or human approval gates (`Gate 1` spec review / `Gate 2` merge sign-off).
2. **Blind Specs & Double-Reading Token Burn:** Without an Explore-grounded planning contract or adaptive pipeline modes, Coordinators either send vague specs or force Planner and Coder to read the same large files twice.
3. **Self-Grading Tests & Silent Tampering:** Nothing stops a worker from modifying failing tests to report green, or returning `exit 0` on zero matched test files (**empty-pass failure**).
4. **Unbootstrapped Child Worktrees:** Orca's `worker-start --worktree new-child` creates a clean Git checkout that lacks untracked `.env*`, `node_modules`, `.venv`, and project-local `.agents/` skills; naively symlinking `node_modules` breaks bundlers like Next.js, Turbopack, and Metro.
5. **No Asymmetric Model Routing or Quota Fallback:** The default skill gives no multi-vendor role routing strategy and no safe recovery when one CLI provider hits rate limits (`429`) mid-pipeline.

### Why Leverage Orca Instead of Single-Harness Orchestrators?
Orchestrators built solely around **Claude Code subagents** or **Antigravity `/swarm`** work only inside one app and one vendor's model pool.
By building on **Orca** with `orca-orchestrator`, **any** Coordinator harness (Antigravity, Claude Code, Codex CLI, Cursor, or OpenCode) can dispatch the best CLI per role across real Git worktrees without vendor lock-in.

| Capability | Single-Harness Orchestrators (Claude-only / Antigravity `/swarm`) | Orca Default `orchestration` Skill | `orca-orchestrator` (This Project) |
| :--- | :--- | :--- | :--- |
| **Multi-Vendor Worker Routing (`codex`, `claude`, `antigravity`, `cursor`, `opencode`)** | Locked to host vendor | Supported manually | Role-specialized asymmetric defaults + quota fallback chains |
| **Coordinator Portability** | Host-specific only | Works with Orca CLI | Portable across Antigravity, Claude Code, Codex, Cursor, OpenCode |
| **SDLC Topologies & Adaptive Cost Modes** | Varies / ad-hoc | None (raw `worker-start` primitives) | `FULL_SDD`, `FAST_DELIVERY`, `BUILD_AND_VERIFY`, `REFACTOR` + 3 general DAG modes |
| **Explore-Grounded Specs & Reuse Inventory** | Manual prompting | None | Automated `inventory` + disposable Explore digest (`file:L<start>-L<end>`) |
| **Test Integrity (`Blind Red TDD` + `anti-tamper`)** | Prompt-only | None | Git-ancestry `anti-tamper` check + `verify-handoff` Line-1 gates |
| **Anti-Empty-Pass & Screenshot Verification** | Prompt-only | None | Rejects `< 4`-line / zero-evidence outputs and missing UI screenshots |
| **Child Worktree Hydration (`.env*`, `node_modules`, `.venv`, `.agents`)** | Host-dependent | Manual `--setup` hooks | CoW `cp --reflink=auto` (no symlinks) + clean `.git/info/exclude` |

---

## Core Benefits for Orca Users

- **Drop-In Upgrade Over Orca's Default Skill:** Install once and replace ad-hoc `--spec` prompts with battle-tested workflows, role playbooks, templates, and [pipeline-helper.sh](./skills/orchestration/scripts/pipeline-helper.sh).
- **Right-Sized Token Cost (~25-55% Savings on Scoped Work):** The **Complexity Gate** blocks multi-agent overhead on 1-2 file tasks, while `FAST_DELIVERY`, `BUILD_AND_VERIFY`, and `REFACTOR` modes skip redundant reads and blind Red steps when unnecessary.
- **Deterministic Guardrails in Code, Not Just Prompts:** Git ancestry `anti-tamper`, Line-1 status checks, `Anti-Empty-Pass` gates, and CoW worktree dependency hydration run automatically in shell scripts.
- **Cross-CLI Resilience:** Mix models by role (for example, reasoning model for Critique/Planning, `codex` for Blind Red TDD/Implementation/Review) and fail over cleanly across `*_FALLBACK_CHAIN` tiers when quota runs out without losing the worktree or burning retry counters.
- **Zero Lock-In for Your Team:** Uses your existing Antigravity + Codex + Claude defaults out of the box, or switches via 1-command presets (`codex-claude`, `claude-only`, `codex-only`, `cursor-mixed`).

---

## Main Workflow

`orca-orchestrator` separates **decision-making**, **test authoring**, **implementation**, **verification**, and **code review** across Orca worker dispatches backed by `.pipeline/<slug>/` artifacts and child Git worktrees:

```mermaid
flowchart LR
    Req["User Request"] --> Gate{"Complexity Gate"}
    Gate -->|"1-2 files / trivial"| Direct["Execute Directly"]
    Gate -->|"SDD Engineering"| SDD["1. Inventory + Explore + spec.md"]
    Gate -->|"Research / Audit"| Fan["PARALLEL_FANOUT (Shards -> Critic)"]
    Gate -->|"Docs / RFC / Infra"| PV["PRODUCE_AND_VERIFY (Executor -> Critic)"]
    Gate -->|"Multi-stage Deps"| DAG["CUSTOM_DAG (task-create --deps)"]

    SDD --> G1{"Gate 1: Spec & Reuse Digest"}
    G1 -->|"FULL_SDD"| Red["2. Tester P1: Blind Red (RED_COMMIT)"]
    G1 -->|"FAST / BUILD_AND_VERIFY / REFACTOR"| Code["3. Coder (Isolated Worktree)"]
    Red -->|"red-test-baseline.md"| Code
    Code -->|"changes.md"| Verify["4. Tester P2: Anti-Tamper, E2E & Vision"]
    Verify -->|"FAIL (Max 2)"| Code
    Verify -->|"PASS"| Rev["5. Reviewer: Read-Only 4-Pillar Audit"]
    Rev -->|"NEEDS WORK / BLOCK (Max 2)"| Code
    Rev -->|"SHIP"| Gate2{"Gate 2: PR / MR & Human Sign-Off"}
    Gate2 -.->|"Defect Reported"| Code
```

### Step-by-Step Software Delivery Loop (`SDD_ENGINEERING`)

1. **Complexity Gate & Mode Selection:**
   If a task touches 1-2 files cleanly, execute directly instead of paying a 4x-15x orchestration overhead.
   Otherwise, `"$HELPER" init <slug>` initializes `${MAIN_ROOT}/.pipeline/<slug>/` and configures `.git/info/exclude`.
2. **Explore-Grounded Spec & Gate 1:**
   Coordinator runs `"$HELPER" inventory` to surface repo rules (`AGENTS.md`, `CLAUDE.md`), reusable components/services, and project-local `verify-*` skills, uses a disposable read-only subagent to capture `file:L<start>-L<end>` invariants, drafts `spec.md` (and `adr-draft.md` if architectural), and pauses at **Gate 1** with a 5-Point Review Digest.
3. **Blind Red Test Authoring (`FULL_SDD` Only):**
   **Tester Phase 1** reads ONLY `spec.md`, ADRs, and typed interfaces/schemas (never `src/`/`app/` bodies), writes spec-first tests enforcing Single-Fault Isolation, confirms genuine RED failures, and commits `RED_COMMIT` in a fresh Orca `--worktree new-child`.
4. **Reuse-First Implementation (`Coder`):**
   **Coder** resolves `.env*`, `node_modules`, `.venv`, and `.agents` cleanly via `"$HELPER" resolve` (CoW copies, zero symlinks), implements vertical slices reusing existing components, turns Phase 1 tests Green without touching them, runs scoped checks (`"$HELPER" run-checks`), and writes `changes.md`.
5. **Independent Verification, `anti-tamper` & Visual QA (`Tester Phase 2`):**
   **Tester Phase 2** runs `"$HELPER" verify-handoff <slug> anti-tamper` to prove Coder never modified Phase 1 tests, executes project `verify-*` skills or Playwright/Maestro E2E, captures multi-viewport screenshots when `UI_IMPACT: true`, and writes `test-results.md` (`STATUS: PASS | FAIL`).
6. **Strictly Read-Only 4-Pillar Audit (`Reviewer`) & Smart Fix Loop:**
   **Reviewer** audits `git diff <BASE_BRANCH>...HEAD` across Spec/Entrypoint Parity, Test Integrity (inspecting `TEST_COMMIT` statically if present), Security/Performance, and Type/ADR Compliance, emitting `review.md` (`VERDICT: SHIP | NEEDS WORK | BLOCK`).
   Failures enter a **capped 2-round Fix Loop** with `RETEST_E2E_REQUIRED` short-circuiting so minor fixes skip redundant full E2E runs.
7. **Gate 2 Sign-Off (No Direct Coordinator Edits):**
   Coordinator synthesizes `pr-body.md` and presents diff + screenshots.
   Even if the user catches a defect at Gate 2, Coordinator routes the fix back through `Coder -> Tester/Reviewer` inside the worktree before releasing workers and opening the PR/MR.

### Role Handoff Contract (`.pipeline/<slug>/`)

| Stage / Role | Playbook | Isolation Boundary | Artifact & Line-1 Gate |
| :--- | :--- | :--- | :--- |
| **Coordinator / Planner** | [sdd-engineering.md](./skills/orchestration/workflows/sdd-engineering.md) | Never edits deliverable code directly; grounds specs via read-only exploration | `spec.md` + `adr-draft.md` (checked at Gate 1) |
| **Tester (Phase 1 Red)** | [tester.md](./skills/orchestration/roles/tester.md) | Blind to `src/`/`app/` bodies; reads only `spec.md`, contracts, and ADRs | `red-test-baseline.md` (`STATUS: RED_VERIFIED`) |
| **Coder** | [coder.md](./skills/orchestration/roles/coder.md) | Slice-by-slice in child worktree; forbidden from altering Phase 1 tests | `changes.md` (`STATUS: IMPLEMENTED`) |
| **Tester (Phase 2 Verify)** | [tester.md](./skills/orchestration/roles/tester.md) | Runs `anti-tamper`, scoped checks, `verify-*` skills, E2E, and image audit | `test-results.md` (`STATUS: PASS\|FAIL`) + `screenshots/*.png` |
| **Reviewer** | [reviewer.md](./skills/orchestration/roles/reviewer.md) | Strictly read-only 4-pillar audit; skips redundant full test re-runs on `PASS` | `review.md` (`VERDICT: SHIP\|NEEDS WORK\|BLOCK`) |
| **Executor / Critic** | [executor.md](./skills/orchestration/roles/executor.md), [critic.md](./skills/orchestration/roles/critic.md) | Disjoint `WRITE_SCOPE` shards + primary-source spot-checking | `outputs/<id>.md` (`STATUS: DONE`) + `review.md` (`VERDICT: APPROVED`) |

---

## Install (30-Second Setup)

### Option 1: Flag-Driven Installer (Recommended)

```bash
git clone https://github.com/RinWasBusted/orca-orchestrator.git
cd orca-orchestrator
./scripts/install.sh --target auto
```

Common setup options:

```bash
# Non-Antigravity setup (Claude reasoning + Codex coding/testing)
./scripts/install.sh --target claude,codex --preset codex-claude

# Symlink skills so `git pull` updates all installed harnesses immediately
./scripts/install.sh --target all --symlink

# Install only the core orchestration skill (skip pr-review and rn-testing)
./scripts/install.sh --orchestration-only
```

### Option 2: Agent-Native Setup (`INSTALL.md`)

Give [INSTALL.md](./INSTALL.md) to any coding agent running inside your repo:

```md
Install and configure orca-orchestrator using the instructions in INSTALL.md.
```

### Option 3: Skills CLI & Claude Code Plugin

<details>
<summary><strong>Universal Skills CLI (<code>npx skills</code>)</strong></summary>

```bash
npx skills@latest add RinWasBusted/orca-orchestrator
```

</details>

<details>
<summary><strong>Claude Code Plugin Marketplace</strong></summary>

```bash
claude plugin marketplace add RinWasBusted/orca-orchestrator
claude plugin install orca-orchestrator@rinwasbusted
```

</details>

Verify your Orca binary (`orca` or `orca-ide`), Git version, configured worker CLIs, and companion skills anytime with:

```bash
./skills/orchestration/scripts/pipeline-helper.sh doctor
```

---

## Usage & Adaptive Workflows

Invoke `orchestration` at the start of any non-trivial task; it classifies the work and loads only the matching workflow playbook:

```text
Full SDD feature:     Use orchestration in FULL_SDD mode to add workspace quota limits with unit, integration, and Playwright E2E tests.
Localized bugfix:     Use orchestration in BUILD_AND_VERIFY mode to fix the auth token refresh race in src/auth/session.ts.
Parallel audit:       Use orchestration to audit backend auth, frontend state leaks, and SQL queries in parallel shards and synthesize one report.
Technical RFC:        Use orchestration to draft and independently verify the database sharding RFC before we start implementation.
Multi-stage pipeline: Use orchestration in CUSTOM_DAG mode to extract API schemas, regenerate typed clients, and verify contract parity.
```

<details>
<summary><strong>All 4 workflows and 4 adaptive SDD modes</strong></summary>

### Workflow Router

| Workflow | When to Use | Workspace Strategy | Playbook |
| :--- | :--- | :--- | :--- |
| **`SDD_ENGINEERING`** | Features, APIs, UI/mobile screens, refactors, or verified bugfixes targeting a Git branch/PR | `new-child` worktree | [sdd-engineering.md](./skills/orchestration/workflows/sdd-engineering.md) |
| **`PARALLEL_FANOUT`** | Open-ended research, multi-angle security/code/doc audits, or map-reduce synthesis across shards | `current` (read-only) or `new-child` per shard | [parallel-fanout.md](./skills/orchestration/workflows/parallel-fanout.md) |
| **`PRODUCE_AND_VERIFY`** | Technical docs, RFCs, proposals, data transformations, or DevOps/infra scripts needing independent critique | `current` or `new-child` | [produce-verify.md](./skills/orchestration/workflows/produce-verify.md) |
| **`CUSTOM_DAG`** | Multi-stage pipelines with mixed roles or explicit task dependency graphs (`task-create --deps`) | Per-task (`current` or `new-child`) | [custom-dag.md](./skills/orchestration/workflows/custom-dag.md) |

### Adaptive SDD Modes (Right-Sizing Rigor vs. Token Cost)

| `PIPELINE_MODE` | When to Use | `TDD_RED_PHASE` | Active Worker Sequence | Token Profile |
| :--- | :--- | :---: | :--- | :--- |
| **`FULL_SDD`** | New domain logic, state machines, auth/security/concurrency, multi-module APIs | `required` | `Explore -> Spec + Gate 1 -> Tester P1 (Red) -> Coder -> Tester P2 -> Reviewer -> Gate 2` | Maximum rigor; Explore isolates deep reads |
| **`FAST_DELIVERY`** | Standard UI screens, CRUD, medium features needing upfront contract alignment | `skip` | `Explore -> Spec + Gate 1 -> Coder -> Tester P2 (Verify & E2E) -> Reviewer -> Gate 2` | **~25-35% fewer tokens** (skips Red phase) |
| **`BUILD_AND_VERIFY`** | Clear 2-5 file features or localized bugfixes with known target paths | `skip` | `Inventory + Gate 1 -> Coder (reads once, implements + tests) -> Tester P2 (if UI) -> Reviewer` | **~45-55% fewer tokens** (zero double-reading) |
| **`REFACTOR`** | Structural refactoring while preserving external contracts and behavior | `skip` | `Explore -> Spec + Gate 1 -> Coder -> (Tester P2 if UI) -> Reviewer -> Gate 2` | **~40-50% fewer tokens** (fast path on non-UI) |

</details>

---

## Harness Principles & Structural Enforcement

Instead of relying on polite prompt reminders alone, core engineering rules are backed by deterministic checks in [pipeline-helper.sh](./skills/orchestration/scripts/pipeline-helper.sh) and Git history:

<details>
<summary><strong>All 10 principles and what enforces each one</strong></summary>

| Principle | Failure Mode Prevented | Structural Enforcement |
| :--- | :--- | :--- |
| **`earned-complexity-gate`** | Paying a 4x-15x multi-agent token multiplier on trivial 1-2 file tasks | Complexity Gate in [SKILL.md](./skills/orchestration/SKILL.md#L17-L26) requires parallel tracks, context isolation, or adversarial separation |
| **`explore-grounded-specs`** | Blind specifications and Planner + Coder double-reading the same subsystem | `inventory` + disposable read-only subagent digest (`file:L<start>-L<end>` invariants) embedded in `spec.md` |
| **`blind-red-tdd`** | Coder writing tautological tests that pass buggy code | Tester P1 writes & commits `RED_COMMIT` from `spec.md` + typed contracts without reading `src/`/`app/` bodies |
| **`git-anti-tamper`** | Coder silently editing failing Phase 1 tests to report green | `verify-handoff anti-tamper` checks `RED_COMMIT..HEAD` ancestry, uncommitted diffs, and auto-excludes distinct `TEST_COMMIT` for Reviewer diff inspection |
| **`anti-empty-pass`** | Reporting `exit 0` after matching 0 files/tests or writing 1-line summaries | `verify-handoff output` rejects `< 4` lines or `DONE`/`APPROVED` without an `Evidence`/`Verification` section; `tester-p2` requires `.png` files when `UI_IMPACT: true` |
| **`single-fault-isolation`** | Combining multiple invalid inputs so one check masks a broken sibling rule | Reviewer Pillar 2 rejects masked negative tests; requires one violated constraint per failure test case |
| **`cow-worktree-isolation`** | Bundler symlink escapes (Next.js, Turbopack, Metro) and dirty `git status` | `bootstrap_worktree()` uses CoW reflinks (`cp --reflink=auto`), isolated `bun`/`pnpm` installs, and `.git/info/exclude` without touching tracked `.gitignore` |
| **`coordinator-never-edits`** | Bypassing tests/audits by hotfixing inside the Coordinator session (even post-Gate 2) | Playbooks forbid direct Coordinator source edits; all defects route back through `Coder -> Tester/Reviewer` |
| **`reactive-wakeup`** | Polling loops (`orchestration check`, `sleep`, status polling) wasting tokens | Launch workers via `worker-start`, end turn immediately, and wake on Orca `worker_done` events |
| **`quota-safe-fallback`** | Burning capped `fix_round` retries when an API provider hits `429` / usage limits | Release stalled dispatch without incrementing `fix_round`, keep `<worktree_handle>`, and re-launch the next tier in `*_FALLBACK_CHAIN` |

</details>

Read the full engineering breakdown in [docs/architecture.md](./docs/architecture.md).

---

## Make It Yours (Multi-Harness & Model Profiles)

Every frontier CLI and model has different strengths.
Out of the box, [config/profiles.env](./skills/orchestration/config/profiles.env) uses an asymmetric **Antigravity + Codex + Claude** routing profile (`codex` for SDD implementation, blind testing, and review; `antigravity` `gemini-4-hydrogen` / `claude-sonnet-5-5` for critique and general fan-out shards; automated cross-vendor quota fallback).

Any Orca user can switch CLI mixes via [config/presets/](./skills/orchestration/config/presets/codex-claude.env) or write local overrides without editing skill files:

| Preset | Coordinator / Critic | SDD Coder | Tester (P1 / P2) | Reviewer | Install Command |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `antigravity-codex-claude` *(Default)* | `antigravity` | `codex` | `codex` | `codex` | `./scripts/install.sh --preset antigravity-codex-claude` |
| `codex-claude` | `claude` | `codex` | `codex` | `claude` | `./scripts/install.sh --preset codex-claude` |
| `claude-only` | `claude` | `claude` | `claude` | `claude` | `./scripts/install.sh --preset claude-only` |
| `codex-only` | `codex` | `codex` | `codex` | `codex` | `./scripts/install.sh --preset codex-only` |
| `cursor-mixed` | `claude` | `cursor` | `codex` | `claude` | `./scripts/install.sh --preset cursor-mixed` |

Configuration resolves in strict precedence order:
1. Explicit environment variables (`ORCA_WORKER_AGENT`, `ORCA_SDD_CODER_AGENT`, `ORCA_CLI_COMMAND`, etc.)
2. `$ORCA_ORCH_CONFIG`
3. Repository-local `<MAIN_ROOT>/.orca-orchestrator.env`
4. User global `${XDG_CONFIG_HOME:-$HOME/.config}/orca-orchestrator/profiles.env`
5. Built-in [skills/orchestration/config/profiles.env](./skills/orchestration/config/profiles.env)

See [docs/harness-adapters.md](./docs/harness-adapters.md) and [harness-compatibility.md](./skills/orchestration/references/harness-compatibility.md) for capability mappings across **Antigravity**, **Claude Code**, **Codex CLI**, **Cursor**, and **OpenCode**, plus Linux `orca` vs. GNOME screen-reader protection.

---

## Included Skills & Project Verification Integration

| Skill | Role | Highlights | Entry Point |
| :--- | :--- | :--- | :--- |
| **`orchestration`** *(Core)* | Multi-Agent Coordinator & SDLC Router | Adaptive SDD + `PARALLEL_FANOUT` + `PRODUCE_AND_VERIFY` + `CUSTOM_DAG` + `pipeline-helper.sh` | [skills/orchestration/SKILL.md](./skills/orchestration/SKILL.md) |
| **`pr-review`** *(Optional Companion)* | Standalone Pull Request & Diff Auditor | 5-axis rubric (Correctness, Security, Test Rigor, Architecture, Performance) + Anti-Nitpick rule; defers to `roles/reviewer.md` inside active SDD runs | [skills/pr-review/SKILL.md](./skills/pr-review/SKILL.md) |
| **`rn-testing`** *(Optional Companion)* | React Native & Expo QA Protocol | Hardware vs. web-viability triage, Playwright strictly on Mobile (`390x844`) & Tablet (`768x1024`), Maestro native fallback, 5-point visual rubric | [skills/rn-testing/SKILL.md](./skills/rn-testing/SKILL.md) |

When a target repository defines project-local `.agents/skills/verify-*/SKILL.md` (or `.claude`/`.codex` equivalents), `inventory` attaches them automatically so `Tester` Phase 2 uses your app's own isolated `Launch -> Doctor -> Drive -> Evidence -> Cleanup` workflow instead of ad-hoc server scripts.

---

## Automated Verification & CI

Every change to skills, links, manifests, or helper scripts is verified by [check-skills.mjs](./scripts/check-skills.mjs) and [test-pipeline-helper.sh](./tests/test-pipeline-helper.sh) in GitHub Actions across **Ubuntu** and **macOS**:

```bash
npm run ci
```

The test suite creates real temporary Git repositories and child worktrees to verify `init`, `resolve`, CoW dependency copying without symlinks, `.git/info/exclude`, `inventory`, `verify-handoff`, `Anti-Empty-Pass`, `anti-tamper` across commit ancestry, `ORCA_SDD_CODER_AGENT` override isolation, `run-checks`, `doctor`, and `install.sh`.

---

## License

[MIT](./LICENSE)
