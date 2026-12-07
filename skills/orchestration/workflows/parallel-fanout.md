---
mode: PARALLEL_FANOUT
workspace_default: current
summary: Open-ended research, multi-angle codebase/security/doc audits, batch analysis, or map-reduce synthesis across independent shards
---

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
    C -.->|"NEEDS_REVISION (Capped)"| S1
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
4. Create per-shard instruction files in `${PIPELINE_DIR}/tasks/<shard-id>.md` so every worker only loads its own shard contract.
5. Run `"$HELPER" verify-handoff <task-slug> brief`.
   If open questions remain or the fan-out spans many expensive shards, confirm the shard plan with the user before dispatching.

### Step 2: Concurrent Worker Dispatch
Every shard receives **only** the explicit skills listed on its row in `brief.md` Section 3 (capability slots such as `code_review`, `adr`, `ui_web`, or concrete installed skill names such as `security-review`; use `NONE` when no extra skill applies).
For each shard, compile a self-contained spec with `"$HELPER" render-spec` (wiring `executor` + that shard's exact `--skill` list + `output` template + `WRITE_SCOPE`), then launch all independent shard workers in parallel using `FAST_WORKER_AGENT` / `FAST_WORKER_MODEL_ARGS` (or `CODER_AGENT` / `CODER_MODEL_ARGS` for code-heavy shards) and wait per `WAKEUP_MODE` in `${HARNESS_ADAPTER_FILE}`:

```bash
SPEC_FILE="$("$HELPER" render-spec "<slug>" "<shard-id>" \
  --role executor \
  --skill "<shard-skills-or-NONE>" \
  --input "brief.md" \
  --input "tasks/<shard-id>.md" \
  --output "outputs/<shard-id>.md" \
  --template output \
  --constraint "WRITE_SCOPE: <READ_ONLY_PROJECT | disjoint paths>")"

$ORCA_BIN orchestration worker-start \
  --task-title "[Shard: <shard-id>] <Short Objective> [Pipeline: ${PIPELINE_DIR}] [Helper: ${HELPER}]" \
  --spec-file "$SPEC_FILE" \
  --worktree <current | new-child --base-branch <BASE_BRANCH> --name "fanout/<slug>-<shard-id>"> \
  --agent "$FAST_WORKER_AGENT" $FAST_WORKER_MODEL_ARGS --json
```

If using task graphs, create tasks first with `task-create` and pass `--task <task_id>`.
Track each `<shard-id>` -> `<dispatch_id>` and `<output_path>`.

### Step 3: Collect & Anti-Empty-Pass Check
As workers complete:
1. Run `"$HELPER" verify-handoff <task-slug> output "outputs/<shard-id>.md"` for every finished shard.
2. Reject any shard whose output is empty, missing `STATUS: DONE`, or lacks concrete verifiable evidence/counts.
3. If a shard reports `STATUS: BLOCKED` / `STATUS: FAILED` or exhausts quota, either advance to the next tier from `"$HELPER" role-chain <fast_worker|coder>` or send targeted guidance via `send --to "dispatch:<id>"`.

### Step 4: Grounded Cross-Check & Synthesis (`Critic`)
Once all shards reach `STATUS: DONE`:
1. Compile and dispatch **one** `Critic` worker (`WORKER_AGENT` / `WORKER_MODEL_ARGS`) using `critic` + `critic-review` template (pass `--skill code_review` for code/security-audit fan-outs, or omit `--skill` for pure research/doc synthesis):
   ```bash
   CRITIC_SPEC="$("$HELPER" render-spec "<slug>" "critic" \
     --role critic \
     --skill "<code_review-for-code-audits-or-NONE>" \
     --input "brief.md" \
     --output "review.md" \
     --template critic-review \
     --constraint "READ_ONLY_PROJECT: inspect primary sources and outputs/*.md; synthesize final-report.md if APPROVED")"

   $ORCA_BIN orchestration worker-start \
     --task-title "[Critique & Synthesize] <Title> [Pipeline: ${PIPELINE_DIR}] [Helper: ${HELPER}]" \
     --spec-file "$CRITIC_SPEC" \
     --worktree current \
     --agent "$WORKER_AGENT" $WORKER_MODEL_ARGS --json
   ```
   Wait per `WAKEUP_MODE`.
2. `Critic` cross-checks all `${PIPELINE_DIR}/outputs/<shard-id>.md` files against primary sources, writes `${PIPELINE_DIR}/review.md`, and compiles `${PIPELINE_DIR}/final-report.md` when `APPROVED`.
3. Run `"$HELPER" verify-handoff <task-slug> output "review.md"`.
   - If `NEEDS_REVISION` or `REJECTED`, send revision instructions ONLY to the failing shard worker(s) (max `${MAX_FIX_ROUNDS}` rounds total across the run), then re-run `Critic`.
   - If `revision_round > MAX_FIX_ROUNDS`, halt and escalate the unresolved discrepancy to the user.

### Step 5: Release & Deliver
1. Release all settled workers via `$ORCA_BIN orchestration worker-release --dispatch "<dispatch_id>"`.
2. If shards produced isolated Git worktrees with code/file edits, present the diff/merge plan for user confirmation before merging.
3. Present the concise executive synthesis to the user with clickable links to `${PIPELINE_DIR}/final-report.md` and `${PIPELINE_DIR}/outputs/*.md`.
4. **If handing off findings to a downstream `SDD_ENGINEERING` Coordinator:** Point ONLY to `${PIPELINE_DIR}/final-report.md` (not raw overlapping shard reports) and declare `GATE_1_MODE` explicitly.
