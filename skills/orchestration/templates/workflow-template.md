---
mode: MY_WORKFLOW_MODE
workspace_default: current
summary: Concise one-line trigger describing when the Coordinator should choose this workflow
---

# Workflow: <Human-Readable Workflow Title>

Use this workflow when `WORKFLOW_MODE` is **`MY_WORKFLOW_MODE`**.
Describe in 1 to 2 sentences what this workflow achieves and what its final deliverable is.

---

## 1. Stage Wiring Contract

| Stage (`stage-id`) | Config Role Key | `--role` / `--template` | Explicit `--skill` Wiring | `--output` | `--worktree` | Handoff Gate |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `<stage-1>` | `worker` | `executor` / `output` | `<capability-slot \| skill-name \| NONE>` | `outputs/<stage-1>.md` | `current \| new-child` | `verify-handoff <slug> output "outputs/<stage-1>.md"` |
| `<verify>` | `reviewer` | `critic` / `critic-review` | `code_review \| NONE` | `review.md` | `current` | `verify-handoff <slug> output "review.md"` |

---

## 2. Step-by-Step Execution Lifecycle

### Step 1: Initialize & Write `brief.md`
1. Load config/adapters and initialize the shared pipeline directory and workspace inventory:
   ```bash
   eval "$("$HELPER" config-env)"
   eval "$("$HELPER" init <task-slug>)"
   "$HELPER" inventory
   ```
2. Draft `${PIPELINE_DIR}/brief.md` from `${TEMPLATES_DIR}/brief-template.md` (`WORKFLOW_MODE: MY_WORKFLOW_MODE`), declaring per-stage `WRITE_SCOPE`, `Skills (--skill)`, `OUTPUT_PATH`, and verifiable exit criteria.
3. Run `"$HELPER" verify-handoff <task-slug> brief`.

### Step 2: Compile & Dispatch Stage Workers
For each stage, resolve its agent via `"$HELPER" resolve-role <role-key>`, compile one self-contained spec with `"$HELPER" render-spec`, and dispatch via `${RUNTIME_ADAPTER_FILE}` (`${HARNESS_ADAPTER_FILE}` for wait strategy):

```bash
eval "$("$HELPER" resolve-role "<role-key>")"
STAGE_SPEC="$("$HELPER" render-spec "<slug>" "<stage-1>" \
  --role executor \
  --skill "<capability-slot-or-skill-name>" \
  --input "brief.md" \
  --output "outputs/<stage-1>.md" \
  --template output \
  --constraint "WRITE_SCOPE: <READ_ONLY_PROJECT | disjoint paths>")"

# Dispatch STAGE_SPEC using ${RUNTIME_ADAPTER_FILE} with $AGENT, $MODEL_ARGS,
# task title "[<stage-1>] <Title> [Pipeline: ${PIPELINE_DIR}] [Helper: ${HELPER}]",
# and worktree <current | new-child --base-branch <BASE_BRANCH> --name "wf/<slug>-<stage-1>">.
```

Wait per `WAKEUP_MODE` in `${HARNESS_ADAPTER_FILE}`, then verify each output with `"$HELPER" verify-handoff <slug> output "outputs/<stage-1>.md"`.

### Step 3: Independent Verification & Capped Revision Loop (Max `${MAX_FIX_ROUNDS}` Rounds)
1. Resolve the verifier role (`eval "$("$HELPER" resolve-role reviewer)"`), compile the verifier spec (`--role critic --template critic-review --output review.md --constraint "READ_ONLY_PROJECT: spot-check cited sources directly"`), and launch via `${RUNTIME_ADAPTER_FILE}`.
2. Verify `"$HELPER" verify-handoff <slug> output "review.md"`.
3. If `NEEDS_REVISION` or `REJECTED`, forward only `[BLOCKER]` and `[MAJOR]` findings to the responsible worker via `${RUNTIME_ADAPTER_FILE}` (halt and escalate if `revision_round > MAX_FIX_ROUNDS`).

### Step 4: Release & Deliver
1. Release settled workers via `${RUNTIME_ADAPTER_FILE}`.
2. Present the final summary with clickable links to `${PIPELINE_DIR}/outputs/*.md` and `${PIPELINE_DIR}/review.md`.
