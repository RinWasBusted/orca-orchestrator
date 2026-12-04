# Workflow: Custom Task DAG (`task-create --deps`)

Use this workflow when `WORKFLOW_MODE` is **`CUSTOM_DAG`**.
It is designed for multi-stage pipelines that do not fit a single template, such as `Extract -> Transform -> Validate -> Report` or cross-repo dependency chains managed via Orca's native task graph.

---

## 1. Core DAG Rules

1. **Explicit Run & Task Graph:** Always create an Orca Run first, then register tasks with explicit `--deps` JSON arrays before launching downstream workers.
2. **External Handoff Per Node:** Every node writes its structured result to `${PIPELINE_DIR}/outputs/<node-id>.md` with a valid Line-1 `STATUS:` header so downstream nodes consume clean artifacts instead of raw transcripts.
3. **Disjoint Write Scopes:** Parallel nodes sharing `--worktree current` MUST NOT edit overlapping files; use `--worktree new-child` whenever concurrent code/file mutations touch shared directories.
4. **Verifier Gate Before Final Delivery:** Always include at least one final `Critic` / `Reviewer` node (`${ROLES_DIR}/critic.md` or `${ROLES_DIR}/reviewer.md`) depending on the terminal leaf nodes.

---

## 2. Step-by-Step Execution Lifecycle

### Step 1: Initialize Run & `brief.md`
1. Run `eval "$("$HELPER" init <task-slug>)"`.
2. Create the Orca Run and capture `<run_id>`:
   ```bash
   $ORCA_BIN orchestration run-create --objective "<DAG goal>" --json
   ```
3. Draft `${PIPELINE_DIR}/brief.md` from `${TEMPLATES_DIR}/brief-template.md` (`WORKFLOW_MODE: CUSTOM_DAG`), listing every DAG node ID, its dependencies, `WORKSPACE_MODE`, `WRITE_SCOPE`, `OUTPUT_PATH`, and exit criteria.
4. Write per-node spec files in `${PIPELINE_DIR}/tasks/<node-id>.md` (referencing `${ROLES_DIR}/executor.md` or `${ROLES_DIR}/critic.md` constraints) if nodes require distinct instructions.
5. Run `"$HELPER" verify-handoff <task-slug> brief`.

### Step 2: Register Task Graph
Register each node in Orca with `--deps`:
```bash
$ORCA_BIN orchestration task-create \
  --run "$RUN_ID" \
  --task-title "[<node-id>] <Title> [Pipeline: ${PIPELINE_DIR}]" \
  --spec-file "${PIPELINE_DIR}/tasks/<node-id>.md" \
  --deps '["<upstream_task_id>"]' \
  --json
```
Use `$ORCA_BIN orchestration gate-create --task <task_id> --question "..."` whenever a DAG branch requires explicit human approval before proceeding.

### Step 3: Wave-by-Wave Dispatch & Verification
1. Launch all ready root nodes (whose `--deps` are satisfied) in parallel via `worker-start --task <task_id> --worktree ... --agent ... --json` and **end your turn immediately**.
2. As `worker_done` events arrive, run `"$HELPER" verify-handoff <task-slug> output "outputs/<node-id>.md"` for each completed node.
   Never trigger downstream dependent tasks until upstream outputs pass `verify-handoff` with non-empty evidence.
3. Update task status (`task-update`) if needed and dispatch the next ready wave of tasks until the terminal `Critic` node completes (`VERDICT: APPROVED`).
4. Apply the same capped 2-round revision rule (`send --to "dispatch:<id>"`) on any failed verification node.

### Step 4: Release & Cleanup
Release all settled dispatches (`worker-release --dispatch "<id>"`) and present the final DAG outputs with clickable links to `${PIPELINE_DIR}/outputs/*.md` and `${PIPELINE_DIR}/review.md`.
