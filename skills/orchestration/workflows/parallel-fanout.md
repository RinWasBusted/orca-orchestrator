# Workflow: Parallel Fan-Out & Synthesis (Map-Reduce)

Use this workflow when `WORKFLOW_MODE` is **`PARALLEL_FANOUT`**.
It covers multi-angle codebase/security/documentation audits, open-ended research across multiple domains, and batch file or module analysis where independent tracks can run concurrently.

---

## 1. Topology

```mermaid
flowchart LR
    A["Request"] --> B["1. Coordinator: Brief & Shard Partition"]
    B --> S1["2a. Executor (Shard 1)"]
    B --> S2["2b. Executor (Shard 2)"]
    B --> SN["2c. Executor (Shard N)"]
    S1 -->|"outputs/shard-1.md"| C["3. Critic / Cross-Checker"]
    S2 -->|"outputs/shard-2.md"| C
    SN -->|"outputs/shard-N.md"| C
    C -->|"VERDICT: APPROVED"| D["4. Final Synthesis & Delivery"]
    C -.->|"NEEDS_REVISION (Max 2)"| S1
```

---

## 2. Step-by-Step Execution Lifecycle

### Step 1: Initialize Run, Partition Shards & Write `brief.md`
1. Run `eval "$("$HELPER" init <task-slug>)"` and create an Orca Run:
   ```bash
   $ORCA_BIN orchestration run-create --objective "<concise goal>" --json
   ```
2. Run `"$HELPER" inventory` to inspect the workspace surface without deep-reading every file upfront.
3. Draft `${PIPELINE_DIR}/brief.md` from `${TEMPLATES_DIR}/brief-template.md` (`WORKFLOW_MODE: PARALLEL_FANOUT`).
   Define explicit, non-overlapping shards (`shard-1`, `shard-2`, ..., `shard-N`).
   - **For read-only research/audits:** Set `WORKSPACE_MODE: current`, `GIT_COMMIT_REQUIRED: false`, and give each shard a unique `OUTPUT_PATH` (`${PIPELINE_DIR}/outputs/<shard-id>.md`).
   - **For concurrent project edits:** Set `WORKSPACE_MODE: new-child` (one worktree per shard) OR give each shard a strictly disjoint `WRITE_SCOPE` file list plus its own `OUTPUT_PATH`.
4. Create per-shard instruction files in `${PIPELINE_DIR}/tasks/<shard-id>.md` (or pass concise shard scope in `--task-title` + `--spec-file "${ROLES_DIR}/executor.md"`) so every worker only loads its own shard contract.
5. Run `"$HELPER" verify-handoff <task-slug> brief`.
   If open questions remain or the fan-out spans many expensive shards, confirm the shard plan with the user before dispatching.

### Step 2: Concurrent Worker Dispatch
Launch all independent shard workers in parallel using `FAST_WORKER_AGENT` / `FAST_WORKER_MODEL_ARGS` (or `CODER_AGENT` / `CODER_MODEL_ARGS` if a shard writes non-trivial code or scripts), then **end your turn immediately** for Reactive Wakeup:

```bash
$ORCA_BIN orchestration worker-start \
  --task-title "[Shard: <shard-id>] <Short Objective> [Pipeline: ${PIPELINE_DIR}]" \
  --spec-file "${ROLES_DIR}/executor.md" \
  --worktree <current | new-child --base-branch <BASE_BRANCH> --name "fanout/<slug>-<shard-id>"> \
  --agent "$FAST_WORKER_AGENT" $FAST_WORKER_MODEL_ARGS --json
```

If using Orca task graphs, create tasks first with `task-create` and pass `--task <task_id>`.
Track each `<shard-id>` -> `<dispatch_id>` and `<output_path>`.

### Step 3: Collect & Anti-Empty-Pass Check
As `worker_done` notifications arrive:
1. Run `"$HELPER" verify-handoff <task-slug> output "outputs/<shard-id>.md"` for every finished shard.
2. Reject any shard whose output is empty, missing `STATUS: DONE`, or lacks concrete `Evidence & Verification Counts`.
3. If a shard reports `STATUS: BLOCKED` or `STATUS: FAILED` (or exhausted quota), either trigger quota fallback along the active `CODER_FALLBACK_CHAIN` / `WORKER_FALLBACK_CHAIN` (from `"$HELPER" profiles`) or send targeted guidance via `send --to "dispatch:<id>"`.

### Step 4: Grounded Cross-Check & Synthesis (`Critic`)
Once all shards reach `STATUS: DONE`:
1. Dispatch **one** `Critic` worker (`WORKER_AGENT` / `WORKER_MODEL_ARGS` - strong reasoning tier) using `${ROLES_DIR}/critic.md`:
   ```bash
   $ORCA_BIN orchestration worker-start \
     --task-title "[Critique & Synthesize] <Title> [Pipeline: ${PIPELINE_DIR}]" \
     --spec-file "${ROLES_DIR}/critic.md" \
     --worktree current \
     --agent "$WORKER_AGENT" $WORKER_MODEL_ARGS --json
   ```
   End your turn immediately for Reactive Wakeup.
2. `Critic` must:
   - Cross-check all `${PIPELINE_DIR}/outputs/<shard-id>.md` files for contradictions, blind spots, or duplicate findings.
   - Spot-check cited `file:line` references, URLs, or verification counts directly against primary sources (never rubber-stamp shard summaries).
   - Write `${PIPELINE_DIR}/review.md` (`VERDICT: APPROVED | NEEDS_REVISION | REJECTED`) and, when `APPROVED`, compile `${PIPELINE_DIR}/final-report.md` (or verify the Coordinator's synthesis target).
3. Run `"$HELPER" verify-handoff <task-slug> output "review.md"`.
   - If `NEEDS_REVISION` or `REJECTED`, send revision instructions ONLY to the failing shard worker(s) (max **2** rounds total across the run), then re-run `Critic`.
   - If `revision_round > 2`, halt and escalate the unresolved discrepancy to the user.

### Step 5: Release & Deliver
1. Release all settled workers via `$ORCA_BIN orchestration worker-release --dispatch "<dispatch_id>"`.
2. If shards produced isolated Git worktrees with code/file edits, present the diff/merge plan for user confirmation before merging.
3. Present the concise executive synthesis to the user with clickable links to `${PIPELINE_DIR}/final-report.md` and `${PIPELINE_DIR}/outputs/*.md`.
4. **If handing off findings to a downstream `SDD_ENGINEERING` Coordinator:** Reference `${SKILL_DIR}/SKILL.md`, point ONLY to `${PIPELINE_DIR}/final-report.md` (do not instruct the downstream Coordinator to re-read overlapping raw shard reports), and declare `GATE_1_MODE` explicitly.
