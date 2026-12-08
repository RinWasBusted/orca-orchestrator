# Vision: Easy Multi-Agent, Multi-Harness Workflows & Coordination

`orca-orchestrator` exists to make **multi-agent, multi-harness software engineering and general task orchestration easy** by making **workflows** and **agent coordination** simple to create, compose, share, and verify.

Today, the framework runs on **Orca** (`runtime.backend: "orca"`) as its default coordinator runtime.
Making the **coordinator tool itself flexible and pluggable** (so teams can swap Orca for alternative runtimes or harness-native subagent runners) is an explicit **later goal**.

---

## 1. The Problem We Solve

Modern AI engineering already spans multiple models, CLIs, and host harnesses (`Antigravity`, `Claude Code`, `Codex CLI`, `Cursor`, `OpenCode`, `Gemini`).
In practice, getting multiple agents and harnesses to collaborate reliably breaks down in two places:

1. **Single-Harness & Single-Vendor Lock-In:**
   Teams are forced to choose between host-bound orchestrators (only working inside one IDE or vendor model pool) or brittle ad-hoc shell/prompt wiring that breaks as soon as someone switches harnesses, hits a quota wall, or switches models.
2. **High Friction When Creating Workflows & Coordination:**
   Even when a runtime can launch background workers, turning raw worker primitives into a reliable team workflow requires reinventing role boundaries, spec compilation, skill injection, workspace isolation, worktree hydration, and verification gates from scratch every time.

`orca-orchestrator` bridges both gaps by turning **workflow creation** and **agent coordination** into clean, declarative, reusable building blocks that work across harnesses and agent CLIs.

---

## 2. Core Design Principles

1. **Workflow Creation First (Minutes, Not Monoliths):**
   Creating a custom multi-agent workflow or team topology should feel like assembling modular blocks - not writing 500-line prompt monoliths or debugging raw CLI plumbing.
   Users and coding agents should be able to drop a Markdown playbook into `~/.config/orchestration/workflows/`, repo-local `.orchestration/workflows/`, or a shareable `workflow_packs` directory and wire stages using reusable **roles**, **skills/capabilities**, **canonical report templates**, and **verification gates**.
2. **Multi-Agent, Multi-Harness by Default:**
   The Coordinator can live in **any** host harness (`Antigravity`, `Claude Code`, `Codex CLI`, `Cursor`, `OpenCode`), while each stage dispatches the best-fit worker CLI/model with automatic quota fallback (`role-chain`).
   Host harness differences stay isolated in `adapters/`, coordinator runtime CLI commands stay isolated in `runtimes/` (`RUNTIME_ADAPTER_FILE`), while personal machine settings stay outside the repo in `~/.config/orchestration/config.json`.
3. **Coordination Contracts Over Prompt Magic:**
   Handoffs (`spec.md`, `brief.md`, `changes.md`, `test-results.md`, `review.md`, `outputs/*.md`), `anti-tamper` git ancestry checks, `anti-empty-pass` evidence checks, CoW/APFS worktree dependency hydration, and polyglot scoped checks are enforced deterministically by helpers and schemas rather than hopeful prompt reminders.
4. **Composable, Standalone Domain Skills:**
   Domain knowledge (`/setup`, `/adr`, `/ui-verify`, `/rn-testing`, `/ship`, `/pr-review`, or project-local `verify-*` skills) must remain useful standalone in single-agent sessions and attach cleanly to orchestrated stages via their own `scripts/pipeline-hook.sh` helpers without coupling domain-specific bash code into orchestration core or crashing when optional packs are missing.
5. **Decoupled Coordinator Boundary (Prepare Today, Swap Later):**
   Orca solves hard runtime orchestration problems today, so we build pragmatically on Orca now without treating Orca's CLI syntax as the permanent identity of workflows, roles, or domain skills.
   Every new abstraction should keep **what the team does** (workflows, roles, inputs, outputs, constraints, verification) separate from **which coordinator tool launches and messages workers**.

---

## 3. Now vs. Later Roadmap

| Horizon | Focus Area | Concrete Scope |
| :--- | :--- | :--- |
| **Now (Primary Focus)** | **Easy Workflow & Coordination Creation** | Composable building blocks (`workflow-template.md`, `render-spec`, `list-workflows`, `workflow_packs`, `custom_roles`), agent-assisted workflow scaffolding, clean validation (`doctor`), and clear per-stage skill/template wiring. |
| **Now (Primary Focus)** | **Multi-Agent + Multi-Harness Ergonomics** | Seamless installation (`install.sh`, `npx skills`, `.claude-plugin/`), `/setup` machine probing, quota fallback chains, harness adapters (`adapters/`), worktree hydration, and zero-config repo `inventory`. |
| **Next (Transition)** | **Isolate Runtime Plumbing** | Move direct `$ORCA_BIN orchestration ...` verbs out of role contracts, standalone skills, and workflow templates into runtime-neutral helper/adapter boundaries, and validate `runtime.backend` cleanly. |
| **Later (Target Evolution)** | **Flexible Coordinator Tool** | Make `runtime.backend` genuinely pluggable so the same workflows, roles, templates, and handoffs can run on Orca, harness-native subagents/teams, lightweight headless CLI runners, or custom coordinators. |

---

## 4. Architectural Boundary (Target Model)

```text
User Request & Global Machine Config (~/.config/orchestration/config.json)
  |
  +--> Workflows & Coordination Topologies (Built-in, Drop-In, Workflow Packs)
  |      |-- Stage wiring: role + skills/capabilities + inputs + template + gate
  |
  +--> Host Harness Adapter (adapters/: antigravity, generic, ...)
  |      |-- Exploration strategy, wakeup mode (reactive | poll | manual), image support
  |
  +--> Deterministic Coordination Helpers (pipeline-helper.sh)
  |      |-- render-spec, verify-handoff, anti-tamper, inventory, run-checks, worktree hydration
  |
  +--> Coordinator Runtime Adapter & Backend (runtimes/, runtime.backend)
         |-- Current default: Orca CLI adapter (runtimes/orca.md: worker-start, send, task-create, gate-create, worker-release)
         +-- Later goal: Pluggable runtime adapters (native subagents, CLI/tmux runners, custom engines)
```

---

## 5. Non-Goals & Guardrails

To keep the project sharp and faithful to this vision, we explicitly avoid:

- **Single-Harness Lock-In:** Never assume every Coordinator runs in only one IDE or has access to one vendor's subagent API.
- **Hardcoded Personal Environments:** Never bake personal home paths, model IDs, or private repo conventions into shared playbooks or scripts.
- **Over-Engineered Runtime Rewrites Before Ergonomics:** Do not spend energy building a custom low-level process supervisor while Orca already handles worker execution, until workflow authoring, multi-harness usability, and runtime boundaries are rock-solid.
- **Unnecessary Coordinator Coupling in New Features:** When adding new workflows, templates, roles, or standalone skills, avoid embedding coordinator-specific verbs or storage assumptions where `render-spec`, `${PIPELINE_DIR}`, or adapters can keep them portable.
