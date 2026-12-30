# orca-orchestrator

A modular, config-driven framework that makes **multi-agent, multi-harness collaboration** easy by simplifying how **workflows** and **agent coordination** are created, shared, and verified.

Most agent setups force a bad trade-off: either lock your team inside a single vendor harness (Claude Code-only subagents or Antigravity `/swarm`), or wire brittle prompts around raw worker CLI primitives with no reusable workflow structure, no spec grounding, and no verification gates.
**`orca-orchestrator` v4.0 makes workflow and coordination authoring composable across harnesses**, separating coordination mechanics (`orchestration`), user machine config (`~/.config/orchestration/config.json` + standalone `/setup`), harness adapters (`adapters/`), and orthogonal domain skills (`/adr`, `/ui-verify`, `/ship`, `/pr-review`, `/rn-testing`).
Today it uses **Orca's multi-CLI runtime** as the default coordinator backend, while evolving toward a **flexible, pluggable coordinator tool** as a later goal - see [VISION.md](./VISION.md).

![Multi-Agent Orchestrator coordinating Antigravity, Claude, and Codex workers across isolated Git worktrees through a Planner -> Red Tester -> Coder -> Tester -> Reviewer pipeline with human verification gates](docs/assets/orca-orchestrator-hero.png)

*Coordinating heterogeneous AI CLI workers (`Antigravity`, `Claude`, `Codex`, `OpenCode`, `Gemini`) from any host harness across isolated Git worktrees through a deterministic `PLANNER (Human Gate 1) -> RED TESTER -> CODER -> TESTER -> REVIEWER (Human Verify)` workflow (currently backed by Orca).*

---

## Why `orca-orchestrator`?

### 1. Easy Multi-Agent, Multi-Harness Workflow & Coordination Creation
Building multi-agent teams from scratch usually means rewriting prompt monoliths, manual skill injection, and ad-hoc handoff checks for every new process.
With `orca-orchestrator`, creating a new workflow or coordination pattern takes four reusable pieces ([Creating Custom Workflows](./docs/creating-workflows.md)):
1. **Declarative Playbook Metadata:** Drop a Markdown workflow into `~/.config/orchestration/workflows/`, repo-local `.orchestration/workflows/`, or a shareable `workflow_packs` folder and discover it automatically via `list-workflows`.
2. **Logical Roles & Quota Fallbacks:** Reuse built-in roles (`executor`, `critic`, `coder`, `tester`, `reviewer`) or define `custom_roles` (or pack-bundled `roles/`) resolved cleanly via `resolve-role` and `role-chain`.
3. **Per-Stage Skill Wiring:** Attach portable capability slots (`code_review`, `ui_web`, `ui_mobile`, `e2e_web`, `adr`, `ship`) or concrete skill names per stage via `render-spec --skill`, with skill-specific hooks isolated inside each skill's `scripts/pipeline-hook.sh`.
4. **Canonical Templates & Gates:** Inline verified report templates (`templates/*.md` or pack-bundled templates) and enforce deterministic handoffs with `verify-handoff` and `anti-tamper`.

### 2. Why Not Single-Harness Orchestrators or Raw Orca Primitives Alone?
Orchestrators built solely around **Claude Code subagents** or **Antigravity `/swarm`** lock your workflow inside one app and one vendor's model pool.
Meanwhile, Orca solves hard runtime execution (launching heterogeneous CLIs in isolated worktrees with completion wakeups), **but Orca's built-in `orchestration` skill only teaches low-level CLI verbs** (`worker-start`, `send`, `task-create`, `gate-create`, `worker-release`) and leaves every coordination and engineering failure mode unsolved:
1. **No Composable Workflow Authoring or Gate Discipline:** Raw `worker-start --spec` primitives provide no structured lifecycle, role boundaries, or human approval gates (`Gate 1` spec review / `Gate 2` merge sign-off).
2. **Blind Specs & Double-Reading Token Burn:** Without an Explore-grounded planning contract or adaptive pipeline modes, Coordinators either send vague specs or force Planner and Coder to read the same large files twice.
3. **Self-Grading Tests & Silent Tampering:** Nothing stops a worker from modifying failing tests to report green, or returning `exit 0` on zero matched test files (**empty-pass failure**).
4. **Unbootstrapped Child Worktrees:** Raw `worker-start --worktree new-child` creates a clean Git checkout missing untracked `.env*`, `node_modules`, and project-local verification skills; naively symlinking `node_modules` breaks bundlers like Next.js, Turbopack, and Metro.
5. **No Asymmetric Model Routing or Quota Fallback:** Default primitives give no multi-vendor role routing strategy and no safe recovery when one CLI provider hits rate limits (`429`) mid-pipeline.

By layering composable workflows and coordination contracts on top of **Orca today** (and keeping the coordinator boundary clean for **pluggable coordinator backends later** per [VISION.md](./VISION.md)), **any** host harness (`Antigravity`, `Claude Code`, `Codex CLI`, `Cursor`, or `OpenCode`) can coordinate the best CLI per role without single-harness lock-in.

| Capability | Single-Harness Orchestrators (Claude-only / Antigravity `/swarm`) | Orca Default `orchestration` Skill | `orca-orchestrator` v4.0 |
| :--- | :--- | :--- | :--- |
| **Workflow & Coordination Authoring** | Host-bound or ad-hoc prompts | Manual raw CLI wiring | Drop-in workflows, `workflow_packs`, `custom_roles`, `render-spec` compiler, canonical templates |
| **Multi-Vendor Worker Routing** | Locked to host vendor | Supported manually | Config-driven `profiles` + `role-chain` quota fallback in `~/.config/orchestration/config.json` |
| **Coordinator Harness Portability** | Host-specific only | Works with Orca CLI | Harness adapters ([antigravity.md](./skills/orchestration/adapters/antigravity.md), [generic.md](./skills/orchestration/adapters/generic.md)) + configurable `wakeup_mode` |
| **Modular Skill Composition** | Monolithic or host-bound | None | Pure `orchestration` core + standalone `/setup`, `/adr`, `/ui-verify`, `/ship`, `/pr-review`, `/rn-testing` |
| **SDLC Topologies & Adaptive Cost Modes** | Varies / ad-hoc | None | `FULL_SDD`, `FAST_DELIVERY`, `BUILD_AND_VERIFY`, `REFACTOR` + 3 general DAG modes |
| **Test Integrity (`Blind Red TDD` + `anti-tamper`)** | Prompt-only | None | Git-ancestry `anti-tamper` + YAML frontmatter / Line-1 `verify-handoff` gates |
| **Polyglot Scoped Checks & Worktree Hydration** | Host-dependent | Manual `--setup` hooks | 11 language ecosystems, CoW/APFS copies (no symlinks), safe `.git/info/exclude`, isolated per-run logs |
| **Coordinator Runtime Flexibility** | Locked to host runtime | Locked to Orca CLI | Uses Orca today (`runtime.backend: orca`); pluggable coordinator backends planned ([VISION.md](./VISION.md)) |

---

## Core Benefits

- **Easy Workflow & Agent Coordination Creation:** Scaffold custom team pipelines in minutes using [workflow-template.md](./skills/orchestration/templates/workflow-template.md), `~/.config/orchestration/workflows/`, shareable `workflow_packs`, `custom_roles`, and `render-spec`.
- **Zero Personal Hardcoding:** Model IDs, agent CLIs, fallback chains, gate strictness, fix-round caps, and installed sibling skills live in `~/.config/orchestration/config.json` (generated by the standalone `/setup` skill outside the skill directory so updates never wipe user settings).
- **Right-Sized Token Cost (~25-55% Savings on Scoped Work):** The **Complexity Gate** blocks multi-agent overhead on 1-2 file tasks, while `FAST_DELIVERY`, `BUILD_AND_VERIFY`, and `REFACTOR` modes skip redundant reads and blind Red steps when unnecessary.
- **Deterministic Guardrails in Code, Not Just Prompts:** Git ancestry `anti-tamper`, YAML frontmatter / Line-1 status checks, language-agnostic `Anti-Empty-Pass` gates, and OS-aware CoW/APFS worktree dependency hydration run automatically in [pipeline-helper.sh](./skills/orchestration/scripts/pipeline-helper.sh).
- **Zero Per-Repo Setup Required:** `inventory` auto-detects `BASE_BRANCH` (`origin/HEAD`), project rules (`AGENTS.md`, `CLAUDE.md`, `CONTRIBUTING.md`), 11 tech stacks, project-local `verify-*` skills, and runs attached skill hooks (`adr`, `rn-testing`, `ship`) dynamically at runtime.
- **Modular Skill Suite:** Install the full suite or compose only the skills you want - missing optional capabilities degrade gracefully instead of failing.

---

## Main Workflow

`orca-orchestrator` separates **decision-making**, **test authoring**, **implementation**, **verification**, and **code review** across coordinated worker dispatches (currently launched via Orca) backed by `.pipeline/<slug>/` artifacts and child Git worktrees:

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
    Code -->|"changes.md"| Verify["4. Tester P2: Anti-Tamper & Verify"]
    Verify -->|"FAIL (Capped)"| Code
    Verify -->|"PASS"| Rev["5. Reviewer: Read-Only 4-Pillar Audit"]
    Rev -->|"NEEDS WORK / BLOCK (Capped)"| Code
    Rev -->|"SHIP"| Gate2{"Gate 2: Sign-Off & /ship"}
    Gate2 -.->|"Defect Reported"| Code
```

### Role Handoff Contract (`.pipeline/<slug>/`)

| Stage / Role | Playbook | Isolation Boundary | Artifact & Status Gate |
| :--- | :--- | :--- | :--- |
| **Coordinator / Planner** | [sdd-engineering.md](./skills/orchestration/workflows/sdd-engineering.md) | Grounds specs via isolated exploration; delegates defects back to workers | `spec.md` + `adr-draft.md` (checked at Gate 1) |
| **Tester (Phase 1 Red)** | [tester.md](./skills/orchestration/roles/tester.md) | Blind to source bodies; reads only `spec.md`, contracts, and ADRs | `red-test-baseline.md` (`RED_VERIFIED`) |
| **Coder** | [coder.md](./skills/orchestration/roles/coder.md) | Slice-by-slice in child worktree; forbidden from altering Phase 1 tests | `changes.md` (`IMPLEMENTED`) |
| **Tester (Phase 2 Verify)** | [tester.md](./skills/orchestration/roles/tester.md) | Runs `anti-tamper`, polyglot scoped checks, and attached `verify-*` / UI skills | `test-results.md` (`PASS\|FAIL`) + `screenshots/*.png` |
| **Reviewer** | [reviewer.md](./skills/orchestration/roles/reviewer.md) | Strictly read-only 4-pillar audit; skips redundant full test re-runs on `PASS` | `review.md` (`SHIP\|NEEDS WORK\|BLOCK`) |
| **Executor / Critic** | [executor.md](./skills/orchestration/roles/executor.md), [critic.md](./skills/orchestration/roles/critic.md) | Disjoint `WRITE_SCOPE` shards + primary-source spot-checking | `outputs/<id>.md` (`DONE`) + `review.md` (`APPROVED`) |

---

## Install (30-Second Setup)

### Option 1: Installer Script (Recommended)

```bash
git clone https://github.com/RinWasBusted/orca-orchestrator.git
cd orca-orchestrator
./scripts/install.sh --target auto
```

Common install flags:

```bash
# Install only specific modular packs (core, engineering, ui)
./scripts/install.sh --target auto --packs core,engineering

# Symlink skills so `git pull` updates all installed harnesses immediately
./scripts/install.sh --target all --symlink

# Install only the core orchestration skill (skip setup and all sibling packs)
./scripts/install.sh --orchestration-only
```

### Option 2: Agent-Guided Install & Setup (`INSTALL.md` + `/setup`)

Give [INSTALL.md](./INSTALL.md) to any coding agent, or after installing skills invoke the standalone **`/setup`** skill ([skills/setup/SKILL.md](./skills/setup/SKILL.md)) to probe your machine safely, recommend role profiles and quota fallbacks, write `~/.config/orchestration/config.json`, and run `doctor`.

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

Verify your config, Git, Orca binary, configured worker CLIs, and capability skills anytime with:

```bash
./skills/orchestration/scripts/pipeline-helper.sh doctor
```

---

## Included Modular Skills

| Skill | Role | Highlights | Entry Point |
| :--- | :--- | :--- | :--- |
| **`orchestration`** *(Core)* | Multi-Agent Coordinator & Workflow Router | Pure coordination: `SDD_ENGINEERING`, `PARALLEL_FANOUT`, `PRODUCE_AND_VERIFY`, `CUSTOM_DAG`, harness adapters, `pipeline-helper.sh` | [skills/orchestration/SKILL.md](./skills/orchestration/SKILL.md) |
| **`meta-orchestration`** *(Core)* | 2-Tier Program Coordinator | Sequences multi-phase epics across autonomous Phase Orchestrators on isolated child worktrees, `--no-ff` merges, immediate cleanup, and quota-safe recovery | [skills/meta-orchestration/SKILL.md](./skills/meta-orchestration/SKILL.md) |
| **`setup`** *(Standalone)* | Environment Analyzer, Onboarding & Doctor | Secret-safe machine probe, generates & validates `~/.config/orchestration/config.json` | [skills/setup/SKILL.md](./skills/setup/SKILL.md) |
| **`adr`** *(Standalone)* | Architecture Decision Record Lifecycle | Auto-detects ADR dirs (`docs/adr/`, `adr/`, `docs/architecture/decisions/`), drafts, accepts, supersedes, and audits ADRs | [skills/adr/SKILL.md](./skills/adr/SKILL.md) |
| **`ui-verify`** *(Standalone)* | Portable UI/UX & E2E Visual Guardrails | Shift-left checklist, DOM geometry overflow/image checks, multi-viewport 5-point visual rubric with text-only fallback | [skills/ui-verify/SKILL.md](./skills/ui-verify/SKILL.md) |
| **`ship`** *(Standalone)* | Provider-Agnostic PR / MR & Cleanup | Auto-detects GitHub (`gh`), GitLab (`glab`), Bitbucket, or manual Git workflows + post-merge worktree cleanup | [skills/ship/SKILL.md](./skills/ship/SKILL.md) |
| **`pr-review`** *(Optional Companion)* | Standalone Pull Request & Diff Auditor | 5-axis rubric (Correctness, Security, Test Rigor, Architecture, Performance) + Anti-Nitpick rule | [skills/pr-review/SKILL.md](./skills/pr-review/SKILL.md) |
| **`rn-testing`** *(Optional Companion)* | React Native & Expo QA Protocol | Hardware vs. web triage, Playwright on Mobile (`390x844`) & Tablet (`768x1024`), Maestro fallback | [skills/rn-testing/SKILL.md](./skills/rn-testing/SKILL.md) |

Read [VISION.md](./VISION.md), [docs/architecture.md](./docs/architecture.md), [docs/harness-adapters.md](./docs/harness-adapters.md), and [docs/creating-workflows.md](./docs/creating-workflows.md) for the project roadmap, deep technical details, custom workflow authoring, and schema documentation ([config.schema.json](./skills/orchestration/schemas/config.schema.json)).

---

## Automated Verification & CI

Every change to skills, links, manifests, or helper scripts is verified by [check-skills.mjs](./scripts/check-skills.mjs), `shellcheck`, and [test-pipeline-helper.sh](./tests/test-pipeline-helper.sh) in GitHub Actions across **Ubuntu** and **macOS**:

```bash
npm run ci
```

---

## License

[MIT](./LICENSE)
