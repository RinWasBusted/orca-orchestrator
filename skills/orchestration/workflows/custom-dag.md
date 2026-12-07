---
mode: CUSTOM_DAG
workspace_default: current
summary: Multi-stage pipelines with mixed roles, custom_roles, or explicit task dependencies (task-create --deps)
---

# Workflow: Custom Task DAG (`task-create --deps`)

Use this workflow when `WORKFLOW_MODE` is **`CUSTOM_DAG`**.
It is designed for multi-stage pipelines that do not fit a single template, such as `Extract -> Transform -> Validate -> Report`, pipelines using user-defined `custom_roles` from `config.json`, or cross-repo dependency chains managed via the runtime's native task graph.

---

## 1. Core DAG Rules

1. **Explicit Run & Task Graph:** Always create a Run first, then register tasks with explicit `--deps` JSON arrays before launching downstream workers.
2. **External Handoff Per Node:** Every node writes its structured result to `${PIPELINE_DIR}/outputs/<node-id>.md` with a valid status header (YAML frontmatter or Line-1 `STATUS:`) so downstream nodes consume clean artifacts instead of raw transcripts.
3. **Disjoint Write Scopes:** Parallel nodes sharing `--worktree current` MUST NOT edit overlapping files; use `--worktree new-child` whenever concurrent mutations touch shared directories.
4. **Verifier Gate Before Final Delivery:** Always include at least one final `Critic` / `Reviewer` node (`roles/critic.md`, `roles/reviewer.md`, or a registered custom verifier role) depending on the terminal leaf nodes.

---

## 2. Step-by-Step Execution Lifecycle

### Step 1: Initialize Run & `brief.md`
1. Run `eval "$("$HELPER" init <task-slug>)"`.
2. Create the Run and capture `<run_id>`:
   ```bash
   $ORCA_BIN orchestration run-create --objective "<DAG goal>" --json
   ```
3. Draft `${PIPELINE_DIR}/brief.md` from `${TEMPLATES_DIR}/brief-template.md` (`WORKFLOW_MODE: CUSTOM_DAG`), listing every DAG node ID, its role (built-in or from `custom_roles`), explicit per-node `Skills (--skill)` (capability slots like `code_review`/`adr`/`ui_web` or concrete installed skill names), dependencies, `WORKSPACE_MODE`, `WRITE_SCOPE`, `OUTPUT_PATH`, and exit criteria.
4. Write per-node spec files in `${PIPELINE_DIR}/tasks/<node-id>.md` if nodes require distinct instructions.
5. Run `"$HELPER" verify-handoff <task-slug> brief`.

### Step 2: Compile Per-Node Specs & Register Task Graph
For each DAG node, compile a self-contained spec file via `"$HELPER" render-spec` (combining the built-in or `custom_roles` role contract, assigned standalone skills, upstream input paths, output template, and `WRITE_SCOPE` constraints), then register each node with `--deps`:
```bash
NODE_SPEC="$("$HELPER" render-spec "<slug>" "<node-id>" \
  --role "<built-in-or-custom-role>" \
  --skill "<node-skills-or-NONE>" \
  --input "brief.md" \
  --input "outputs/<upstream-node-id>.md" \
  --output "outputs/<node-id>.md" \
  --template "<output | critic-review | review>" \
  --constraint "WRITE_SCOPE: <disjoint paths or READ_ONLY_PROJECT>")"

$ORCA_BIN orchestration task-create \
  --run "$RUN_ID" \
  --task-title "[<node-id>] <Title> [Pipeline: ${PIPELINE_DIR}] [Helper: ${HELPER}]" \
  --spec-file "$NODE_SPEC" \
  --deps '["<upstream_task_id>"]' \
  --json
```
Use `$ORCA_BIN orchestration gate-create --task <task_id> --question "..."` whenever a DAG branch requires explicit human approval before proceeding.

### Step 3: Wave-by-Wave Dispatch & Verification
1. Launch all ready root nodes (whose `--deps` are satisfied) in parallel via `worker-start --task <task_id> --worktree ... --agent "$AGENT" $MODEL_ARGS --json` (using `"$HELPER" role-chain <role>` for agent profiles & quota fallback) and wait per `WAKEUP_MODE` in `${HARNESS_ADAPTER_FILE}`.
2. As nodes settle, run `"$HELPER" verify-handoff <task-slug> output "outputs/<node-id>.md"` for each completed node.
   Never trigger downstream dependent tasks until upstream outputs pass `verify-handoff` with non-empty evidence.
3. Update task status (`task-update`) if needed and dispatch the next ready wave of tasks until the terminal verifier node completes (`VERDICT: APPROVED`).
4. Apply the same capped revision rule (max `${MAX_FIX_ROUNDS}` rounds via `send --to "dispatch:<id>"`) on any failed verification node.

### Step 4: Release & Cleanup
Release all settled dispatches (`worker-release --dispatch "<id>"`) and present the final DAG outputs with clickable links to `${PIPELINE_DIR}/outputs/*.md` and `${PIPELINE_DIR}/review.md`.
