# Workflow: Produce & Verify (General Deliverables)

Use this workflow when `WORKFLOW_MODE` is **`PRODUCE_AND_VERIFY`**.
It handles non-SDD tasks that create or transform concrete deliverables without needing full TDD `FULL_SDD` machinery, such as technical documentation, RFCs, proposals, data migrations/conversions, DevOps/infrastructure scripts, or single-track research reports.

---

## 1. Topology

```mermaid
flowchart LR
    A["Request"] --> B["1. Planner: brief.md"]
    B -->|"Optional Gate 1"| C["2. Executor: Produce Deliverable"]
    C -->|"outputs/result.md"| D["3. Critic: Grounded Verification"]
    D -->|"VERDICT: APPROVED"| E["4. Deliver"]
    D -.->|"NEEDS_REVISION (Max 2)"| C
```

---

## 2. Step-by-Step Execution Lifecycle

### Step 1: Initialize & Write `brief.md`
1. Run `eval "$("$HELPER" init <task-slug>)"` and `"$HELPER" inventory` to gather context paths.
2. Draft `${PIPELINE_DIR}/brief.md` from `${TEMPLATES_DIR}/brief-template.md`:
   - Set `WORKFLOW_MODE: PRODUCE_AND_VERIFY`.
   - Set `WORKSPACE_MODE: current` (for standalone files/docs) or `new-child` (if modifying an existing repo where a clean branch/PR diff is desired).
   - Set `GIT_COMMIT_REQUIRED: true | false` explicitly.
   - Define `WRITE_SCOPE`, `OUTPUT_PATH` (`${PIPELINE_DIR}/outputs/result.md` plus any target deliverable paths), `VERIFICATION_COMMANDS` (if applicable, e.g. linter, schema validator, dry-run script, link checker), and `Exit Criteria`.
3. Run `"$HELPER" verify-handoff <task-slug> brief`.
   If there are open questions (`- [ ]`) or high-impact changes, present a short summary of `brief.md` and get user confirmation before dispatching.

### Step 2: Execute (`roles/executor.md`)
Choose the worker profile matching the deliverable (from `"$HELPER" profiles --export`):
- **Code/Script/Infra heavy:** `CODER_AGENT` / `CODER_MODEL_ARGS` (with fallback via `CODER_FALLBACK_CHAIN`).
- **Docs/Analysis/Design heavy:** `WORKER_AGENT` / `WORKER_MODEL_ARGS` (with fallback via `WORKER_FALLBACK_CHAIN`).

Dispatch `Executor` and **end your turn immediately** for Reactive Wakeup:

```bash
$ORCA_BIN orchestration worker-start \
  --task-title "Execute: <Title> [Pipeline: ${PIPELINE_DIR}]" \
  --spec-file "${ROLES_DIR}/executor.md" \
  --worktree <current | new-child --base-branch <BASE_BRANCH> --name "task/<slug>"> \
  --agent "$AGENT" $MODEL_ARGS --json
```

On `worker_done`, verify `"$HELPER" verify-handoff <task-slug> output "outputs/result.md"`.

### Step 3: Grounded Verification (`roles/critic.md`)
Dispatch `Critic` (`WORKER_AGENT` / `WORKER_MODEL_ARGS`) to verify the deliverable against `brief.md` and primary sources:

```bash
$ORCA_BIN orchestration worker-start \
  --task-title "Verify: <Title> [Pipeline: ${PIPELINE_DIR}]" \
  --spec-file "${ROLES_DIR}/critic.md" \
  --worktree <same worktree as Executor> \
  --agent "$WORKER_AGENT" $WORKER_MODEL_ARGS --json
```

On `worker_done`, verify `"$HELPER" verify-handoff <task-slug> output "review.md"`.

### Step 4: Capped Revision Loop (Max 2 Rounds)
- If `review.md` reports `VERDICT: APPROVED`, proceed to Step 5 (never block on `[NIT]` items).
- If `NEEDS_REVISION` or `REJECTED`:
  1. Increment `revision_round` (starts at `0`).
     If `revision_round > 2`, halt, release workers, and escalate to the user with `outputs/result.md` and `review.md`.
  2. Forward only `[BLOCKER]` and `[MAJOR]` findings to the existing Executor via `$ORCA_BIN orchestration send --to "dispatch:<executor_dispatch_id>"`, end your turn, then re-verify with `Critic`.

### Step 5: Release & Deliver
1. Release settled workers via `$ORCA_BIN orchestration worker-release --dispatch "<dispatch_id>"`.
2. Present the deliverable path(s), verification evidence from `review.md`, and next steps (such as PR/MR creation if `WORKSPACE_MODE: new-child` and `GIT_COMMIT_REQUIRED: true`).
