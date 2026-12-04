# orca-orchestrator

Multi-agent coding without a harness turns one uncertain model into four competing slop generators.
Throughput without verification is not engineering; if you want agents to move fast in parallel, you have to isolate context, enforce blind testing, and verify every handoff deterministically in code first.

**`orca-orchestrator` turns Orca into a disciplined engineering team.**
It coordinates **Planner, Blind Red Tester, Coder, Independent Verifier, and Read-Only Auditor** workers across isolated Git worktrees using Explore-grounded specs, Git-ancestry anti-tamper gates, Copy-on-Write dependency bootstrapping, and asymmetric multi-CLI routing across Antigravity, Claude Code, Codex CLI, Cursor, and OpenCode.

![Orca Multi-Agent Orchestrator coordinating parallel workers inside an isolated child worktree](docs/assets/orca-workflow-preview.png)

*Orca IDE running a multi-agent SDD pipeline in an isolated child worktree with parallel worker dispatches and `.pipeline/` handoff artifacts (private project paths, names, and file trees blurred).*

---

## Install

### Option 1: Interactive / Flag-Driven Installer (Recommended)

```bash
git clone https://github.com/RinWasBusted/orca-orchestrator.git
cd orca-orchestrator
./scripts/install.sh --target auto
```

Useful installer flags:

```bash
# Non-Antigravity setup (Claude reasoning + Codex coding/testing)
./scripts/install.sh --target claude,codex --preset codex-claude

# Symlink skills so `git pull` updates installed harnesses immediately
./scripts/install.sh --target all --symlink

# Install only the core orchestration skill (skip pr-review and rn-testing)
./scripts/install.sh --orchestration-only
```

### Option 2: Agent-Native Setup (`INSTALL.md`)

Point any coding agent at [INSTALL.md](./INSTALL.md):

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

Verify your runtime, Orca binary, agent CLIs, and companion skills anytime with:

```bash
./skills/orchestration/scripts/pipeline-helper.sh doctor
```

---

## Get Started

Two steps:

1. Keep the built-in **Antigravity + Codex + Claude** defaults, or switch to another preset with `./scripts/install.sh --preset <name>`.
2. Invoke `orchestration` whenever a task justifies multi-agent coordination (or ask Orca to run a feature, audit, refactor, or task DAG).

That is it.
The Coordinator evaluates the **Complexity Gate** first (handling trivial 1-2 file edits directly), picks the lightest workflow that fits the risk profile, and supervises workers through Gate 1 (spec approval) and Gate 2 (final merge sign-off).

---

## Usage

Describe the engineering outcome you want; `orchestration` classifies the request, resolves paths and profiles dynamically, and dispatches the right sequence of workers.

```text
Full SDD feature:     Use orchestration in FULL_SDD mode to add workspace quota limits with unit, integration, and Playwright E2E tests.
Localized bugfix:     Use orchestration in BUILD_AND_VERIFY mode to fix the auth token refresh race in src/auth/session.ts.
Parallel audit:       Use orchestration to audit backend auth, frontend state leaks, and SQL queries in parallel shards and synthesize one report.
Technical RFC:        Use orchestration to draft and independently verify the database sharding RFC before we start implementation.
Multi-stage pipeline: Use orchestration in CUSTOM_DAG mode to extract API schemas, regenerate typed clients, and verify contract parity.
```

<details>
<summary><strong>The 4 workflows and 4 adaptive SDD modes</strong></summary>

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

## Pipeline Topology & Roles

```mermaid
flowchart LR
    Req["User Request"] --> Gate{"Complexity Gate"}
    Gate -->|"1-2 files / trivial"| Direct["Execute Directly"]
    Gate -->|"SDD Engineering"| SDD["Explore + spec.md -> Gate 1"]
    Gate -->|"Research / Audit"| Fan["PARALLEL_FANOUT (Shards -> Critic)"]
    Gate -->|"Docs / RFC / Infra"| PV["PRODUCE_AND_VERIFY (Executor -> Critic)"]
    Gate -->|"Multi-stage Deps"| DAG["CUSTOM_DAG (task-create --deps)"]

    SDD -->|"FULL_SDD"| Red["Tester P1: Blind Red (RED_COMMIT)"]
    SDD -->|"FAST / BUILD_AND_VERIFY / REFACTOR"| Code["Coder (Child Worktree)"]
    Red -->|"red-test-baseline.md"| Code
    Code -->|"changes.md"| Verify["Tester P2: Verify, E2E & anti-tamper"]
    Verify -->|"FAIL (Max 2)"| Code
    Verify -->|"PASS"| Rev["Reviewer: 4-Pillar Read-Only Audit"]
    Rev -->|"NEEDS WORK / BLOCK (Max 2)"| Code
    Rev -->|"SHIP"| Gate2["Gate 2: PR / MR & Human Sign-Off"]
```

Every worker reads and writes structured handoff artifacts inside `${MAIN_ROOT}/.pipeline/<slug>/` instead of dumping multi-thousand-line transcripts into chat:

| Role | Playbook | Isolation Boundary | Deliverable & Line-1 Gate |
| :--- | :--- | :--- | :--- |
| **Coordinator / Planner** | [sdd-engineering.md](./skills/orchestration/workflows/sdd-engineering.md) | Never edits deliverable code directly; grounds specs via disposable read-only subagent | `spec.md` + `adr-draft.md` (verified at Gate 1) |
| **Tester (Phase 1 Red)** | [tester.md](./skills/orchestration/roles/tester.md) | Blind to `src/`/`app/` implementation bodies; reads only `spec.md`, contracts, and ADRs | `red-test-baseline.md` (`STATUS: RED_VERIFIED`) |
| **Coder** | [coder.md](./skills/orchestration/roles/coder.md) | Works slice-by-slice in child worktree; forbidden from editing Phase 1 tests | `changes.md` (`STATUS: IMPLEMENTED`) |
| **Tester (Phase 2 Verify)** | [tester.md](./skills/orchestration/roles/tester.md) | Runs `anti-tamper`, scoped checks, `verify-*` skills, Playwright/Maestro E2E, and vision audit | `test-results.md` (`STATUS: PASS\|FAIL`) + `screenshots/*.png` |
| **Reviewer** | [reviewer.md](./skills/orchestration/roles/reviewer.md) | Strictly read-only 4-pillar audit; never re-runs passing test suites unnecessarily | `review.md` (`VERDICT: SHIP\|NEEDS WORK\|BLOCK`) |
| **Executor / Critic** | [executor.md](./skills/orchestration/roles/executor.md), [critic.md](./skills/orchestration/roles/critic.md) | Disjoint `WRITE_SCOPE` shards + primary-source spot-checking | `outputs/<id>.md` (`STATUS: DONE`) + `review.md` (`VERDICT: APPROVED`) |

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

Deep dive into every subsystem: [docs/architecture.md](./docs/architecture.md).

---

## Make It Yours (Multi-Harness & Model Profiles)

Every frontier CLI and model has different strengths.
Out of the box, [config/profiles.env](./skills/orchestration/config/profiles.env) uses the default **Antigravity + Codex + Claude** asymmetric profile (`codex` for SDD implementation, blind testing, and review; `antigravity` `gemini-4-hydrogen` / `claude-sonnet-5-5` for critique and general fan-out shards; automated cross-vendor quota fallback).

To switch to another CLI mix without touching a single prompt file, apply a preset from [config/presets/](./skills/orchestration/config/presets/codex-claude.env) or write your own override:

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

See [docs/harness-adapters.md](./docs/harness-adapters.md) and [harness-compatibility.md](./skills/orchestration/references/harness-compatibility.md) for tool mappings across **Antigravity**, **Claude Code**, **Codex CLI**, **Cursor**, and **OpenCode**, as well as Linux `orca` vs. GNOME screen-reader protection.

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
