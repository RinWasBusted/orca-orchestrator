---
name: orchestration
description: >-
  General-purpose Orca multi-agent orchestrator supporting both Spec-Driven Software Engineering (SDD Fail-to-Pass TDD,
  FAST_DELIVERY, BUILD_AND_VERIFY, REFACTOR) and general multi-agent workflows (parallel research/audits, document & report production,
  batch migrations, DevOps/infra automation, and custom task DAGs).
  Use whenever the user asks for Orca workers, multi-agent coordination, parallel task delegation, or structured multi-role pipelines.
---

# Orca Multi-Agent Orchestrator Protocol (v3.2 - Harness-Portable & Explore-Grounded)

This skill governs how any supported AI coding harness (Antigravity, Claude Code, Codex CLI, Cursor, or OpenCode) acts as a **Coordinator / Tech Lead** using the **Orca** multi-agent runtime (`$ORCA_BIN orchestration ...`).
It routes each request to the lightest workflow that fits the problem, prevents blind specs and double-reading bloat via isolated read-only exploration, enforces workspace/file-ownership isolation, and blocks empty or ungrounded verification passes.

---

## 1. Complexity Gate (Earned Complexity)

Multi-agent orchestration adds coordination overhead and multiplies token usage (typically 4x to 15x compared to a single turn).
Before launching Orca workers, verify that at least **one** criterion holds:
1. **Parallel Independent Tracks:** Splitting work across concurrent workers meaningfully reduces latency or keeps individual context windows focused.
2. **Context Isolation / Compression:** Raw exploration would overflow or pollute a single session's context window.
3. **Independent Verification or Worktree Isolation:** The task requires separated roles (such as SDD `Tester -> Coder -> Reviewer` or `Executor -> Critic`), isolated Git worktrees, or multi-CLI agent routing (`codex`, `claude`, `antigravity`, `cursor`, `opencode`).

If a task touches 1 to 2 files or finishes cleanly in a single session, execute it directly or use a single lightweight subagent instead of spinning up an Orca orchestration run.

---

## 2. Environment, Profile Bootstrap & Dynamic Skill Resolution

Resolve the skill directory, Orca CLI binary, and active role profiles once at the start of the session.
Never hardcode a single harness's install path:

```bash
# Discover installed orchestration skill directory across standard harness locations
for _cand in \
  "${ORCA_ORCH_SKILL_DIR:-}" \
  "${PWD}/.agents/skills/orchestration" \
  "${PWD}/.claude/skills/orchestration" \
  "${PWD}/.codex/skills/orchestration" \
  "${HOME}/.agents/skills/orchestration" \
  "${HOME}/.claude/skills/orchestration" \
  "${HOME}/.codex/skills/orchestration" \
  "${HOME}/.gemini/config/skills/orchestration"; do
  if [ -n "$_cand" ] && [ -x "${_cand}/scripts/pipeline-helper.sh" ]; then
    SKILL_DIR="$_cand"
    break
  fi
done

HELPER="${SKILL_DIR}/scripts/pipeline-helper.sh"
eval "$("$HELPER" profiles --export)"
```

`profiles --export` automatically resolves:
- **`ORCA_BIN`:** Honors `$ORCA_CLI_COMMAND`, otherwise auto-detects `orca-ide` or non-GNOME `orca` (avoiding the Linux GNOME screen-reader conflict).
- **Layered Role & Model Profiles (`config/profiles.env`):** Loaded in precedence order:
  1. `${SKILL_DIR}/config/profiles.env` (default Antigravity + Codex + Claude asymmetric profile)
  2. `${XDG_CONFIG_HOME:-$HOME/.config}/orca-orchestrator/profiles.env` (user global override or selected preset)
  3. `${MAIN_ROOT}/.orca-orchestrator.env` (repository-specific override)
  4. `$ORCA_ORCH_CONFIG` and explicit `ORCA_*` environment variables (`ORCA_WORKER_AGENT`, `ORCA_CODER_AGENT`, `ORCA_SDD_CODER_AGENT`, `ORCA_TESTER_AGENT`, `ORCA_TESTER_RED_AGENT`, `ORCA_REVIEWER_AGENT`, plus `*_MODEL_ARGS` and `*_FALLBACK_CHAIN`)
- **Shared Pipeline & Worktree Bootstrap:** Run `eval "$("$HELPER" init <task-slug>)"` to initialize `${MAIN_ROOT}/.pipeline/<task-slug>/` (`outputs/`, `tasks/`, `screenshots/`).
  This works both inside and outside Git repositories.
  Inside Git worktrees, `eval "$("$HELPER" resolve <task-slug>)"` also copies untracked `.env*`, `node_modules`, `.venv`/`venv`, and `.agents`/`.agent` (no symlinks) and registers them in `.git/info/exclude`.
- **Self-Contained Skill:** Do not run `orca skills get orchestration` when this skill directory is installed.
  This skill directory and its `workflows/`, `roles/`, `config/`, and `references/` files are authoritative.
- **Cross-Harness Tool Mapping:** Read [references/harness-compatibility.md](./references/harness-compatibility.md) if coordinating from Claude Code, Codex CLI, Cursor, or OpenCode.

---

## 3. Workflow Router (Progressive Disclosure)

Classify the request first, then **read ONLY the matching workflow playbook** before dispatching workers:

| `WORKFLOW_MODE` | When to Use | Workspace Default | Playbook to Read |
| :--- | :--- | :--- | :--- |
| **`SDD_ENGINEERING`** | Software features, APIs, UI/mobile screens, refactors, or verified bugfixes targeting a Git branch/PR (`FULL_SDD`, `FAST_DELIVERY`, `BUILD_AND_VERIFY`, `REFACTOR`) | `new-child` worktree | [workflows/sdd-engineering.md](./workflows/sdd-engineering.md) |
| **`PARALLEL_FANOUT`** | Open-ended research, multi-angle codebase/security/doc audits, batch analysis, or map-reduce synthesis across independent shards | `current` (read-only) or `new-child` per shard | [workflows/parallel-fanout.md](./workflows/parallel-fanout.md) |
| **`PRODUCE_AND_VERIFY`** | Technical docs, RFCs, reports, data transformations, DevOps/infra scripts, or non-app deliverables needing independent review | `current` or `new-child` | [workflows/produce-verify.md](./workflows/produce-verify.md) |
| **`CUSTOM_DAG`** | Multi-stage pipelines with mixed roles or explicit task dependencies (`task-create --deps`) | Per-task (`current` or `new-child`) | [workflows/custom-dag.md](./workflows/custom-dag.md) |

---

## 4. Workspace Isolation & File-Ownership Rules

Task-level assignment does not prevent two workers from overwriting the same file if they share a directory.
Enforce one of these two isolation rules on every run:

1. **Isolated Worktrees (`--worktree new-child`):**
   - Mandatory for `SDD_ENGINEERING` and whenever multiple workers edit overlapping project files or branches concurrently.
   - In non-SDD parallel edits, assign each worker its own worktree and merge diffs via Coordinator review.
2. **Shared Workspace (`--worktree current`):**
   - Allowed **ONLY** when workers are strictly **read-only** on project files and write solely to dedicated per-worker artifact files (`${PIPELINE_DIR}/outputs/<worker-id>.md`), **OR** when every worker receives a strictly disjoint `WRITE_SCOPE` file list in `brief.md`.
   - Never run two workers with overlapping `WRITE_SCOPE` on `--worktree current`.

---

## 5. Core Orca Dispatch, Reactive Wakeup & Verification Rules

### 5.1 Canonical Orca Commands
- **Create Run (when using task graphs or starting a non-SDD goal):**
  `$ORCA_BIN orchestration run-create --objective "<concise goal>" --json`
- **Start Worker (inline `--spec` or playbook `--spec-file`):**
  ```bash
  $ORCA_BIN orchestration worker-start \
    --task-title "<Task Title> [Pipeline: ${PIPELINE_DIR}]" \
    --spec-file "<role-or-task-spec.md>" \
    --worktree <current | new-child ...> \
    --agent "$AGENT" $MODEL_ARGS --json
  ```
- **Check & Steer:** Use `$ORCA_BIN orchestration check --run "$RUN_ID"` only when Orca asks you to fetch an oversized wake payload (never pass `--from` to `check`), `$ORCA_BIN orchestration send --to "dispatch:<id>"` (or `--to "@all"` for Run-wide broadcasts), `gate-create` / `gate-resolve` for human checkpoints, and `worker-release --dispatch "<id>"` **only after final human acceptance (Gate 2)** so workers remain available for post-review fixes.

### 5.2 Golden Execution Rules
1. **Coordinator Never Edits Deliverable Code/Artifacts Directly (Including Post-Gate 2 Fixes):** Forward any failure or user-reported defect (before or during Gate 2) to the responsible worker via `send --to "dispatch:<id>"` (or re-dispatch `Coder` -> `Tester`/`Reviewer` on the worktree) rather than patching deliverables inside the Coordinator session.
2. **Explore-Grounded Context (No Blindness, No Double-Reading):** Never load full 200+ line source files into the persistent Coordinator context.
   Use a read-only exploration subagent (when supported by your harness - see [references/harness-compatibility.md](./references/harness-compatibility.md)) to inspect deep function bodies/side-effects in a disposable context and return concise `file:line` invariants, or use targeted pattern search plus `<= 80`-line slice reads.
3. **External Artifacts Over Chat Bloat:** Keep inter-agent messages concise and pass file paths inside `${PIPELINE_DIR}/` instead of pasting raw logs or full reports into `send` bodies.
4. **Reactive Wakeup (Zero Polling):** End your turn immediately after launching Orca workers or backgrounding long shell commands.
   Wait for Orca `worker_done` or host async notifications instead of running sleep loops, `orchestration check` watch scripts, or host task-status polling tools.
5. **Anti-Empty-Pass Gate:** Empty tool output, zero inspected targets, or zero executed checks (`exit 0` with nothing matched) is **NEVER** a pass.
   Always verify handoffs with `"$HELPER" verify-handoff <slug> ...` and require concrete, countable evidence in every deliverable.
6. **Quota Fallback (Any Tier):** If `worker-start`, `worker-show`, or `worker-read --source auto` reports quota/rate-limit exhaustion (`429`, `quota`, `usage limit`, `insufficient_quota`) before the worker writes its handoff, release the stalled dispatch (`worker-stop` / `worker-release`), preserve its worktree/output state without incrementing revision counters, and re-launch on the next available agent tier from the role's configured `*_FALLBACK_CHAIN`.
