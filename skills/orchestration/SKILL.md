---
name: orchestration
description: >-
  Portable, config-driven multi-agent orchestrator supporting Spec-Driven Software Engineering (SDD Fail-to-Pass TDD,
  FAST_DELIVERY, BUILD_AND_VERIFY, REFACTOR) and general multi-agent workflows (parallel fan-out, produce & verify,
  and custom task DAGs).
  Use whenever the user asks for multi-agent workers, parallel task delegation, or structured multi-role pipelines.
---

# Modular Multi-Agent Orchestrator Protocol (v4.0)

This skill governs how a **Coordinator / Tech Lead** orchestrates isolated worker agents using the configured coordinator runtime (`${RUNTIME_ADAPTER_FILE}`, currently defaulting to [runtimes/orca.md](./runtimes/orca.md)).
It owns **coordination mechanics only** - user environment/models live in `~/.config/orchestration/config.json` (managed by the standalone `/setup` skill), host harness quirks live in `adapters/`, runtime CLI commands live in `runtimes/`, and domain capabilities (`adr`, `ui-verify`, `ship`, etc.) are composed loosely via capability hooks and their own `scripts/pipeline-hook.sh` helpers.

---

## 1. Complexity Gate (Earned Complexity)

Multi-agent orchestration adds coordination overhead and multiplies token usage (typically 4x to 15x compared to a single turn).
Before launching workers, verify that at least **one** criterion holds:
1. **Parallel Independent Tracks:** Splitting work across concurrent workers meaningfully reduces latency or keeps individual context windows focused.
2. **Context Isolation / Compression:** Raw exploration would overflow or pollute a single session's context window.
3. **Independent Verification or Worktree Isolation:** The task requires separated roles (such as SDD `Tester -> Coder -> Reviewer` or `Executor -> Critic`), isolated Git worktrees, or multi-agent routing.

If a task touches 1 to 2 files or finishes cleanly in a single session, execute it directly or use a single lightweight subagent instead of spinning up an orchestration run.
- **Multi-Phase Escalation:** If a request spans multiple coupled domains or 3+ sequential phases that exceed a single orchestrator session's context window (such as an end-to-end refactor, schema-to-UI epic, or multi-item audit report), hand off sequencing and phase isolation to [meta-orchestration](../meta-orchestration/SKILL.md).

---

## 2. Bootstrap, Config Resolution & Harness Adapter

Locate `pipeline-helper.sh` relative to this `SKILL.md` directory (never hardcode `~/.gemini/...`), then load the shared global config once per session:

```bash
# Resolve HELPER relative to the directory containing this SKILL.md
HELPER="<path-to-this-skill-dir>/scripts/pipeline-helper.sh"
eval "$("$HELPER" config-env)"
```

- **Missing-Config Handshake:** If `CONFIG_MISSING` is `1`, do not invent model names or fallback chains.
  Inform the user that `~/.config/orchestration/config.json` is not configured yet and recommend running the standalone **`/setup`** skill first before launching multi-agent dispatches.
- **Load Host & Runtime Adapters:** Read `${HARNESS_ADAPTER_FILE}` (`adapters/antigravity.md` or `adapters/generic.md`) for host waiting (`WAKEUP_MODE`), exploration, and image conventions, and read `${RUNTIME_ADAPTER_FILE}` (currently `runtimes/orca.md`) for coordinator worker-dispatch commands.
- **Initialize Shared Pipeline Dir:** Run `eval "$("$HELPER" init <task-slug>)"` to initialize `${PIPELINE_DIR}` (`outputs/`, `tasks/`, `screenshots/`, `logs/`).
  This works both inside and outside Git repositories and honors `pipeline.root` from config.
- **Capabilities & Policy Overlays:** `config-env` exports dynamically resolved paths for installed sibling skills (`CAP_ADR`, `CAP_UI_WEB`, `CAP_UI_MOBILE`, `CAP_SHIP`, `CAP_CODE_REVIEW`, `CAP_E2E_WEB` - discovered across sibling dirs, `skill_search_roots`, and native plugin caches), `POLICY_OVERLAYS`, and any external `EXTRA_WORKFLOWS`.
  Attach only capabilities relevant to the task; if a capability is empty (not installed or explicitly disabled), degrade gracefully without failing.

---

## 3. Workflow Router (Progressive Disclosure)

Classify the request first, then **read ONLY the matching workflow playbook** before dispatching workers:

| `WORKFLOW_MODE` | When to Use | Workspace Default | Playbook to Read |
| :--- | :--- | :--- | :--- |
| **`SDD_ENGINEERING`** | Software features, APIs, UI/mobile screens, refactors, or verified bugfixes targeting a Git branch/PR (`FULL_SDD`, `FAST_DELIVERY`, `BUILD_AND_VERIFY`, `REFACTOR`) | `new-child` worktree | [workflows/sdd-engineering.md](./workflows/sdd-engineering.md) |
| **`PARALLEL_FANOUT`** | Open-ended research, multi-angle codebase/security/doc audits, batch analysis, or map-reduce synthesis across independent shards | `current` (read-only) or `new-child` per shard | [workflows/parallel-fanout.md](./workflows/parallel-fanout.md) |
| **`PRODUCE_AND_VERIFY`** | Technical docs, RFCs, reports, data transformations, DevOps/infra scripts, or non-app deliverables needing independent review | `current` or `new-child` | [workflows/produce-verify.md](./workflows/produce-verify.md) |
| **`CUSTOM_DAG`** | Multi-stage pipelines with mixed roles, custom roles (`custom_roles`), or explicit task dependencies (`task-create --deps`) | Per-task (`current` or `new-child`) | [workflows/custom-dag.md](./workflows/custom-dag.md) |

- **Pluggable Workflow Packs & Per-Stage Skill Routing:** If `EXTRA_WORKFLOWS` is non-empty (from `.orchestration/workflows/`, `~/.config/orchestration/workflows/`, or `workflow_packs` in `config.json`), run `"$HELPER" list-workflows` to inspect installed custom workflow modes.
  If the request fits an installed custom workflow mode, read its playbook instead of the built-in ones without modifying this skill.
  Each workflow file explicitly owns its per-stage `--skill` wiring: built-in workflows reference portable capability slots (`code_review`, `ui_web`, `ui_mobile`, `e2e_web`, `adr`, `ship`) so users can swap implementations in `config.json`, while custom workflows (scaffolded from [templates/workflow-template.md](./templates/workflow-template.md)) can reference either capability slots or concrete installed skill names directly via `render-spec --skill`.
  When an attached skill ships its own `scripts/pipeline-hook.sh`, `inventory` and `verify-handoff` invoke it automatically instead of baking skill-specific checks into orchestration core.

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

## 5. Core Runtime Dispatch, Quota Fallback & Execution Rules

### 5.1 Canonical Dispatch Commands
- **Create Run / Task Graph (when using task graphs or non-SDD goals):**
  Follow `${RUNTIME_ADAPTER_FILE}` (e.g. `run-create` and `task-create --deps`).
- **Resolve Role & Compile Self-Contained Worker Spec (`resolve-role` + `render-spec`):**
  Resolve primary or fallback `AGENT` / `MODEL_ARGS` cleanly via `resolve-role`, compile one self-contained `--spec-file` per stage under `${PIPELINE_DIR}/tasks/<stage>-spec.md`, and start the worker via `${RUNTIME_ADAPTER_FILE}`.
  Always include `[Pipeline: ${PIPELINE_DIR}] [Helper: ${HELPER}]` in the task title so workers resolve both paths dynamically without hardcoded install directories:
  ```bash
  eval "$("$HELPER" resolve-role "<role-key>")"
  SPEC_FILE="$("$HELPER" render-spec "<slug>" "<stage-id>" \
    --role "<role>" \
    --skill "<cap-or-skill-path>" \
    --input "<input-path>" \
    --output "<output-path>" \
    --template "<template-name>" \
    --constraint "<non-negotiable-constraint>")"
  # Launch worker using ${RUNTIME_ADAPTER_FILE} with $AGENT, $MODEL_ARGS, and $SPEC_FILE
  ```
  *(Direct `--spec-file "${ROLES_DIR}/<role>.md"` remains supported for minimal dispatches, in which case workers read the matching template from `${TEMPLATES_DIR}/`.)*
- **Check, Steer & Release:** Follow `${RUNTIME_ADAPTER_FILE}` for status checks (`WAKEUP_MODE`), messaging (`send`), human gates (`gate-create`), and releasing settled workers **only after final human acceptance (Gate 2)** so workers remain available for post-review fixes.

### 5.2 Golden Execution Rules
1. **Role Separation (Configured via `ALLOW_COORDINATOR_HOTFIX`):** When `ALLOW_COORDINATOR_HOTFIX` is `false` (default), forward all deliverable defects (including Gate 2 findings) back to the responsible worker via `${RUNTIME_ADAPTER_FILE}` rather than patching deliverables directly in the Coordinator session.
2. **Explore-Grounded Context (No Blindness, No Double-Reading):** Never load full 200+ line source files into the persistent Coordinator context.
   Follow `${HARNESS_ADAPTER_FILE}` to inspect deep function bodies in an isolated explorer/subagent or read targeted `<= 80`-line slices.
3. **External Artifacts Over Chat Bloat:** Keep inter-agent messages concise and pass file paths inside `${PIPELINE_DIR}/` instead of pasting raw logs or full reports into `send` bodies.
4. **Harness-Aware Waiting (`WAKEUP_MODE`):** Follow `${HARNESS_ADAPTER_FILE}` for `reactive` (end turn immediately for push notification), `poll` (check every `POLL_INTERVAL_SEC`), or `manual` waiting.
5. **Anti-Empty-Pass Gate:** Empty tool output, zero inspected targets, or zero executed checks (`exit 0` with nothing matched) is **NEVER** a pass.
   Always verify handoffs with `"$HELPER" verify-handoff <slug> ...` and require concrete, countable evidence in every deliverable.
6. **Config-Driven Quota Fallback (Any Role):** Use `eval "$("$HELPER" resolve-role <role> --tier <n>)"` (or query `"$HELPER" role-chain <role>`) to advance through primary + fallback tiers for any role.
   If the active runtime reports quota/rate-limit exhaustion (`429`, `quota`, `usage limit`, `insufficient_quota`) before the worker writes its handoff, stop/release the stalled dispatch, preserve its worktree/output state without incrementing revision counters, and re-launch with `--tier $((tier + 1))`.
   Halt and escalate to the user if all configured tiers for that role exhaust quota.
