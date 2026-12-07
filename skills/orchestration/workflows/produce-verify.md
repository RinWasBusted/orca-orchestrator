---
mode: PRODUCE_AND_VERIFY
workspace_default: current
summary: Technical docs, RFCs, reports, data transformations, DevOps/infra scripts, or non-app deliverables needing independent review
---

# Workflow: Produce & Verify (General Deliverables)

Use this workflow when `WORKFLOW_MODE` is **`PRODUCE_AND_VERIFY`**.
It handles non-SDD tasks that create or transform concrete deliverables without needing full TDD machinery, such as technical documentation, RFCs, proposals, data migrations/conversions, DevOps/infrastructure scripts, or single-track research reports.

---

## 1. Topology

```mermaid
flowchart LR
    A["Request"] --> B["1. Planner: brief.md"]
    B -->|"Optional Gate 1"| C["2. Executor: Produce Deliverable"]
    C -->|"outputs/result.md"| D["3. Critic: Grounded Verification"]
    D -->|"VERDICT: APPROVED"| E["4. Deliver"]
    D -.->|"NEEDS_REVISION (Capped)"| C
```

---

## 2. Step-by-Step Execution Lifecycle

### Step 1: Initialize & Write `brief.md`
1. Run `eval "$("$HELPER" init <task-slug>)"` and `"$HELPER" inventory` to gather context paths.
2. Draft `${PIPELINE_DIR}/brief.md` from `${TEMPLATES_DIR}/brief-template.md`:
   - Set `WORKFLOW_MODE: PRODUCE_AND_VERIFY`.
   - Set `WORKSPACE_MODE: current` (standalone files/docs) or `new-child` (when modifying an existing repo where a clean branch/PR diff is desired).
   - Set `GIT_COMMIT_REQUIRED: true | false` explicitly.
   - Define `WRITE_SCOPE`, `OUTPUT_PATH` (`${PIPELINE_DIR}/outputs/result.md` plus any target deliverable paths), `VERIFICATION_COMMANDS` (if applicable), and `Exit Criteria`.
3. Run `"$HELPER" verify-handoff <task-slug> brief`.
   If open questions (`- [ ]`) remain or changes are high-impact, confirm `brief.md` with the user before dispatching.

### Step 2: Execute (`roles/executor.md`)
Choose the configured role profile matching the deliverable (on quota exhaustion, advance using `"$HELPER" role-chain <coder|worker>`):
- **Code/Script/Infra heavy:** `CODER_AGENT` / `CODER_MODEL_ARGS` (role key `coder`).
- **Docs/Analysis/Design heavy:** `WORKER_AGENT` / `WORKER_MODEL_ARGS` (role key `worker`).

Explicit per-stage skill wiring:
- **`execute`:** Pass `adr` *(when drafting an ADR/architecture decision)* plus any exact skill name declared in `brief.md` Section 3 (or `NONE`).
- **`critic`:** Pass `code_review` *(for script/infra/code deliverables)* and `adr` *(for ADR deliverables)*, or `NONE` for pure prose/data tasks.

Compile and dispatch `Executor` with `"$HELPER" render-spec` (`executor` + assigned skills + `output` template) and wait per `WAKEUP_MODE` in `${HARNESS_ADAPTER_FILE}`:

```bash
EXEC_SPEC="$("$HELPER" render-spec "<slug>" "execute" \
  --role executor \
  --skill "<assigned-skills-or-NONE>" \
  --input "brief.md" \
  --output "outputs/result.md" \
  --template output \
  --constraint "WRITE_SCOPE: <paths from brief.md>")"

$ORCA_BIN orchestration worker-start \
  --task-title "Execute: <Title> [Pipeline: ${PIPELINE_DIR}] [Helper: ${HELPER}]" \
  --spec-file "$EXEC_SPEC" \
  --worktree <current | new-child --base-branch <BASE_BRANCH> --name "task/<slug>"> \
  --agent "$AGENT" $MODEL_ARGS --json
```

When settled, verify `"$HELPER" verify-handoff <task-slug> output "outputs/result.md"`.

### Step 3: Grounded Verification (`roles/critic.md`)
Compile and dispatch `Critic` (`WORKER_AGENT` / `WORKER_MODEL_ARGS`) to verify the deliverable against `brief.md` and primary sources:

```bash
CRITIC_SPEC="$("$HELPER" render-spec "<slug>" "critic" \
  --role critic \
  --skill "<code_review-for-code-or-adr-for-adrs-or-NONE>" \
  --input "brief.md" \
  --input "outputs/result.md" \
  --output "review.md" \
  --template critic-review \
  --constraint "READ_ONLY_PROJECT: spot-check cited sources directly")"

$ORCA_BIN orchestration worker-start \
  --task-title "Verify: <Title> [Pipeline: ${PIPELINE_DIR}] [Helper: ${HELPER}]" \
  --spec-file "$CRITIC_SPEC" \
  --worktree <same worktree as Executor> \
  --agent "$WORKER_AGENT" $WORKER_MODEL_ARGS --json
```

When settled, verify `"$HELPER" verify-handoff <task-slug> output "review.md"`.

### Step 4: Capped Revision Loop (Max `${MAX_FIX_ROUNDS}` Rounds)
- If `review.md` reports `VERDICT: APPROVED`, proceed to Step 5 (never block on `[NIT]` items).
- If `NEEDS_REVISION` or `REJECTED`:
  1. Increment `revision_round` (starts at `0`).
     If `revision_round > MAX_FIX_ROUNDS`, halt, release workers, and escalate to the user with `outputs/result.md` and `review.md`.
  2. Forward only `[BLOCKER]` and `[MAJOR]` findings to the existing Executor via `$ORCA_BIN orchestration send --to "dispatch:<executor_dispatch_id>"`, wait per `WAKEUP_MODE`, then re-verify with `Critic`.

### Step 5: Release & Deliver
1. Release settled workers via `$ORCA_BIN orchestration worker-release --dispatch "<dispatch_id>"`.
2. Present the deliverable path(s), verification evidence from `review.md`, and next steps (delegating to `${CAP_SHIP}` if PR creation is needed and installed).
