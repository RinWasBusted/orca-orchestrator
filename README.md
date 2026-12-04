# Orca Orchestrator

A harness-portable, multi-agent SDLC and task-DAG orchestrator built on top of the **Orca** runtime.

It turns AI coding agents from single-session "vibe coding" into an auditable engineering pipeline with **Explore-grounded specs**, **Blind Red TDD**, **Git-ancestry anti-tamper verification**, **Copy-on-Write worktree isolation**, and **asymmetric multi-CLI routing** across Antigravity, Claude Code, Codex CLI, Cursor, and OpenCode.

---

## Why This Harness Exists

Multi-agent coding breaks down in predictable ways when orchestrated purely with ad-hoc chat prompts:

1. **Unnecessary Token Multipliers:** Spinning up 4 agents for a 2-file fix wastes 4x to 15x tokens.
   The **Complexity Gate** and **Adaptive Pipeline Modes** (`FULL_SDD`, `FAST_DELIVERY`, `BUILD_AND_VERIFY`, `REFACTOR`) match rigor to actual task risk.
2. **Blind Specs & Double-Reading Tax:** Planners either invent contracts without reading code, or both Planner and Coder read the entire subsystem separately.
   **Explore-Grounded Discovery** isolates deep reads in a disposable read-only subagent and embeds exact `file:L<start>-L<end>` invariants into `spec.md`.
3. **Self-Grading Tests & Silent Tampering:** Let a Coder edit its own failing tests and it can weaken assertions to report green.
   In `FULL_SDD`, a blind **Tester (Phase 1)** commits failing tests (`RED_COMMIT`) before Coder starts, and `pipeline-helper.sh verify-handoff anti-tamper` enforces test immutability across Git history.
4. **Empty "Exit 0" Verification Passes:** Agents frequently declare success after a test command matched zero files.
   Every handoff is gated on Line-1 status contracts, screenshot existence when `UI_IMPACT: true`, and countable primary-source evidence (**Anti-Empty-Pass Gate**).
5. **Broken Child Worktrees:** Symlinking `node_modules` breaks Next.js, Turbopack, and Metro bundlers that reject paths outside the worktree.
   `bootstrap_worktree()` uses CoW reflinks (`cp --reflink=auto`) and `.git/info/exclude` so child worktrees compile cleanly with zero `git status` pollution.

---

## Pipeline Architecture

```mermaid
flowchart LR
    Req["User Request"] --> Gate{"Complexity Gate"}
    Gate -->|"1-2 files / trivial"| Direct["Handle Directly"]
    Gate -->|"SDD Engineering"| SDD["Explore + spec.md -> Gate 1"]
    Gate -->|"Research / Audit"| Fan["PARALLEL_FANOUT (Shards -> Critic)"]
    Gate -->|"Docs / RFC / Infra"| PV["PRODUCE_AND_VERIFY (Executor -> Critic)"]
    Gate -->|"Multi-stage Deps"| DAG["CUSTOM_DAG (task-create --deps)"]

    SDD -->|"FULL_SDD"| Red["Tester P1: Blind Red"]
    SDD -->|"FAST / BUILD_AND_VERIFY / REFACTOR"| Code["Coder (Child Worktree)"]
    Red -->|"red-test-baseline.md"| Code
    Code -->|"changes.md"| Verify["Tester P2: Verify, E2E & Anti-Tamper"]
    Verify -->|"FAIL (Max 2)"| Code
    Verify -->|"PASS"| Rev["Reviewer: 4-Pillar Audit"]
    Rev -->|"NEEDS WORK / BLOCK (Max 2)"| Code
    Rev -->|"SHIP"| Gate2["Gate 2: PR / MR & Human Sign-Off"]
```

Read the full technical breakdown in [docs/architecture.md](./docs/architecture.md).

---

## Installation (30-Second Setup)

### Option 1: Interactive / Flag-Driven Installer (Recommended)

```bash
git clone https://github.com/RinWasBusted/orca-orchestrator.git
cd orca-orchestrator

# Auto-detect installed agent harnesses (~/.agents, ~/.claude, ~/.codex, ~/.gemini, ~/.cursor)
./scripts/install.sh --target auto
```

Common variations:

```bash
# Install with a specific role profile preset (for non-Antigravity setups)
./scripts/install.sh --target claude,codex --preset codex-claude

# Symlink instead of copy so `git pull` updates live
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

Verify your setup anytime with:

```bash
./skills/orchestration/scripts/pipeline-helper.sh doctor
```

---

## Multi-Harness Compatibility & Model Presets

Out of the box, [skills/orchestration/config/profiles.env](./skills/orchestration/config/profiles.env) ships with an asymmetric **Antigravity + Codex + Claude** routing profile (`codex` for SDD implementation, blind testing, and review; `antigravity` `gemini-4-hydrogen` / `claude-sonnet-5-5` for critique and general fan-out shards; automated cross-vendor quota fallback).

Users on other setups can switch presets or override individual roles without editing any prompt file:

| Preset | Coordinator / Critic | SDD Coder | Tester (P1/P2) | Reviewer | Command |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `antigravity-codex-claude` *(Default)* | `antigravity` | `codex` | `codex` | `codex` | `./scripts/install.sh --preset antigravity-codex-claude` |
| `codex-claude` | `claude` | `codex` | `codex` | `claude` | `./scripts/install.sh --preset codex-claude` |
| `claude-only` | `claude` | `claude` | `claude` | `claude` | `./scripts/install.sh --preset claude-only` |
| `codex-only` | `codex` | `codex` | `codex` | `codex` | `./scripts/install.sh --preset codex-only` |
| `cursor-mixed` | `claude` | `cursor` | `codex` | `claude` | `./scripts/install.sh --preset cursor-mixed` |

Overrides resolve in strict order: `ORCA_*` env vars > `$ORCA_ORCH_CONFIG` > `<repo>/.orca-orchestrator.env` > `~/.config/orca-orchestrator/profiles.env` > built-in defaults.
See [docs/harness-adapters.md](./docs/harness-adapters.md) for the full adapter matrix across Antigravity, Claude Code, Codex CLI, Cursor, and OpenCode.

---

## Included Skills

| Skill | Role in Suite | Entry Point |
| :--- | :--- | :--- |
| **`orchestration`** *(Core)* | Adaptive SDD (`FULL_SDD`, `FAST_DELIVERY`, `BUILD_AND_VERIFY`, `REFACTOR`) + General DAGs (`PARALLEL_FANOUT`, `PRODUCE_AND_VERIFY`, `CUSTOM_DAG`) | [skills/orchestration/SKILL.md](./skills/orchestration/SKILL.md) |
| **`pr-review`** *(Optional Companion)* | Standalone 5-axis PR/diff reviewer (`[BLOCKER]` / `[MAJOR]` / `[NIT]` with Anti-Nitpick rule; defers to `roles/reviewer.md` inside active SDD runs) | [skills/pr-review/SKILL.md](./skills/pr-review/SKILL.md) |
| **`rn-testing`** *(Optional Companion)* | React Native & Expo QA triage protocol (Playwright strictly on Mobile `390x844` & Tablet `768x1024` for web-viable flows, Maestro for native hardware) | [skills/rn-testing/SKILL.md](./skills/rn-testing/SKILL.md) |

---

## Verification & Automated Tests

The repository validates YAML frontmatter, relative Markdown links, portability hygiene (no leaked personal home paths), shell syntax, and deterministic helper behavior against real Git worktrees:

```bash
npm run ci
```

See [tests/test-pipeline-helper.sh](./tests/test-pipeline-helper.sh) for end-to-end integration tests covering `init`, `resolve`, `bootstrap_worktree` (no symlinks + `.git/info/exclude`), `verify-handoff`, `Anti-Empty-Pass`, `anti-tamper`, `run-checks`, and layered profile precedence.
