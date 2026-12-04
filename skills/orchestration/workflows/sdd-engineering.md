# Workflow: SDD Software Engineering (SDD v3.2 - Explore-Grounded & Harness-Portable)

Use this workflow when `WORKFLOW_MODE` is **`SDD_ENGINEERING`** (features, APIs, UI/mobile screens, refactors, or verified bugfixes inside a Git repository).
It decouples work across **Explore -> Spec -> (Tester Red) -> Coder -> Tester Verify -> Reviewer** via `${MAIN_ROOT}/.pipeline/<slug>/` handoffs and Git worktree isolation.

---

## 1. Adaptive Pipeline Modes (Right-Sizing Token Cost & Eliminating Double-Reading)

Select `PIPELINE_MODE` in `spec.md` during Step 1 based on task complexity and ambiguity, and confirm it at Gate 1:

| `PIPELINE_MODE` | When to Use | `TDD_RED_PHASE` | Active Worker Sequence | Token & Context Profile |
| :--- | :--- | :---: | :--- | :--- |
| **`FULL_SDD`** *(Default for complex/high-risk logic)* | New domain logic, state machines, security/concurrency/payment flows, multi-module APIs/contracts | `required` | `Explore (subagent) -> Spec + Gate 1 -> Tester P1 (Red) -> Coder (Red->Green) -> Tester P2 (Verify & E2E) -> Reviewer -> Gate 2` | Maximum rigor; Explore isolates deep reads from Coordinator |
| **`FAST_DELIVERY`** | Standard UI screens/components, CRUD, medium features needing upfront spec + contract alignment | `skip` | `Explore / Slice -> Spec + Gate 1 -> Coder (Code + Unit Tests) -> Tester P2 (Verify, E2E & Visual) -> Reviewer -> Gate 2` | **~25-35% fewer tokens** (Skips blind Red phase) |
| **`BUILD_AND_VERIFY`** *(Zero Double-Reading)* | Well-scoped 2-5 file features or localized bugfixes where prompt/upstream QA brief is already clear | `skip` | `Inventory-Only Brief + Gate 1 -> Coder (Reads once, Plans & Implements + Tests) -> Tester P2 (If UI/E2E) -> Reviewer -> Gate 2` | **~45-55% fewer tokens** (Eliminates Coordinator deep-reading tax) |
| **`REFACTOR`** | Restructuring existing components/services/modules while preserving external behavior | `skip` | `Explore / Slice -> Spec + Gate 1 -> Coder (Refactor + Keep Tests Green) -> Tester P2 (If UI) -> Reviewer -> Gate 2` *(If `UI_IMPACT: false` and scoped checks pass cleanly, jump to Reviewer)* | **~40-50% fewer tokens** (Zero contract collision) |

---

## 2. Pipeline Topology & Handoff Contract

```mermaid
flowchart LR
    A["Request"] --> B["1. Explore (Read-Only Subagent) + Spec"]
    B -->|"spec.md + 5-Point Digest"| G1{"Gate 1: Spec Approval"}
    G1 -->|"FULL_SDD"| T1["2. Tester P1: Blind Red"]
    G1 -->|"FAST_DELIVERY / BUILD_AND_VERIFY / REFACTOR"| C["3. Coder: Reuse-First & Shift-Left"]
    T1 -->|"red-test-baseline.md"| C
    C -->|"changes.md"| T2["4. Tester P2: Verify & E2E"]
    T2 -->|"STATUS: FAIL (Fast-Fail)"| C
    T2 -->|"STATUS: PASS"| E["5. Reviewer"]
    E -->|"VERDICT: SHIP"| G2{"Gate 2: PR & Human Sign-off"}
    E -.->|"NEEDS WORK / BLOCK (Smart Fix Loop, Max 2)"| C
    G2 -.->|"User Defect Found"| C
```

Before starting any downstream stage, run `"$HELPER" verify-handoff <feature-slug> <stage>` to verify the upstream artifact and its Line-1 header:

| Stage | Role | Playbook | Deliverable & Required Line-1 Header |
| :--- | :--- | :--- | :--- |
| **1. Plan** | **Planner** (Coordinator) | This workflow | `spec.md` (+ `adr-draft.md` if `ADR_REQUIRED: true`) -> **Gate 1** |
| **2. Red** | **Tester (Phase 1)** *(Only in `FULL_SDD`)* | `roles/tester.md` | `red-test-baseline.md` (`STATUS: RED_VERIFIED\|RED_SKIPPED`) |
| **3. Code** | **Coder** | `roles/coder.md` | `changes.md` (`STATUS: IMPLEMENTED`) |
| **4. Verify** | **Tester (Phase 2)** | `roles/tester.md` | `test-results.md` (`STATUS: PASS\|FAIL`) + `screenshots/*.png` (if `UI_IMPACT: true`) |
| **5. Audit** | **Reviewer** | `roles/reviewer.md` | `review.md` (`VERDICT: SHIP\|NEEDS WORK\|BLOCK` + `RETEST_E2E_REQUIRED: true\|false`) -> **Gate 2** |

---

## 3. Golden Rules of SDD Context Efficiency & Quality

1. **Explore-Grounded Discovery (No Blind Specs, No Coordinator Bloat):**
   - Never read full 200+ line source files, test suites, or overlapping QA reports inside the persistent Coordinator context.
   - In **`FULL_SDD` / `FAST_DELIVERY` / `REFACTOR`:** Run `"$HELPER" inventory` and dispatch an isolated read-only exploration subagent (when supported by your harness - see `references/harness-compatibility.md`) to inspect deep function bodies, side effects, cross-repo parity, and test baselines, returning a concise `<= 2KB` digest of `file:L<start>-L<end>` ranges, signatures, and **Current-State Invariants & Gotchas**.
     (For small 1-3 file checks or harnesses without subagents, the Coordinator may use pattern search plus targeted `<= 80`-line slice reads instead.)
   - In **`BUILD_AND_VERIFY`:** Coordinator runs `"$HELPER" inventory` ONLY (zero deep source reads) and lets `Coder` read target files once.
2. **Embed Verified Invariants in `spec.md` (Kill Double Investigation):** Populate `PROJECT_RULES`, `REQUIRED_SKILLS` (attach any project-local `verify-*/SKILL.md` detected by `inventory` for runtime/API/UI changes, plus UI/testing skills whenever `UI_IMPACT: true`), `Affected Entrypoints`, `VERIFICATION_COMMANDS` (scoped to affected workspaces, never full-monorepo suites when subprojects are untouched), and **Current-State Invariants & Patch Grounding** in `spec.md` so Coder does not re-diagnose known root causes from scratch.
3. **Scoped Checks & Log Truncation:** Run checks scoped to affected subprojects via `"$HELPER" run-checks [check] [target_dir]` (or `VERIFICATION_COMMANDS`) instead of unrelated full suites.

---

## 4. Step-by-Step Execution Lifecycle

### Step 1: Explore, Reuse Inventory & Planning (Planner -> Gate 1)
1. Run `eval "$("$HELPER" init <feature-slug>)"` and `"$HELPER" inventory` to inspect rules (`AGENTS.md`, `CLAUDE.md`, `CONTRIBUTING.md`), monorepo/polyglot manifests, stack skills, reusable UI components, and existing services/hooks/schemas.
   If `MAIN_ROOT` is dirty or on a different branch than `BASE_BRANCH`, create the child worktree first or explore via `git show <BASE_BRANCH>:...` or a read-only exploration subagent.
2. **Deep Grounding (Exploration Subagent or Targeted Slice):**
   - Gather exact function/DTO signatures, affected entrypoints (sync and async), `:L<start>-L<end>` ranges, and **Current-State Invariants** (existing bugs, parity constraints, edge-case traps inside function bodies) into `spec.md` without dumping raw file contents into Coordinator memory.
   - *(Skip deep reads in `BUILD_AND_VERIFY` where user prompt or upstream brief already identifies target paths.)*
3. **Evaluate Architectural Impact:** If the task alters system structure, auth/NFRs, core dependencies, public API/DB schemas, or existing ADRs, read `${REFS_DIR}/adr-lifecycle.md` and draft `adr-draft.md` from `${TEMPLATES_DIR}/adr-template.md` when needed.
4. Draft `${PIPELINE_DIR}/spec.md` from `${TEMPLATES_DIR}/spec-template.md`, filling Section 4.1-4.5 (with line ranges and **Current-State Invariants**), Section 5 (`Affected Entrypoints` + contracts), scoped `VERIFICATION_COMMANDS`, `REQUIRED_SKILLS`, and Section 5.5 (`UI_IMPACT: true`).
5. Run `"$HELPER" verify-handoff <feature-slug> spec`, present the **Gate 1 Review Digest**, and wait for explicit human approval (unless `GATE_1_MODE: auto_if_no_open_questions` was explicitly authorized by the user or an upstream brief with zero unresolved `- [ ]` questions):
   > **Gate 1 Review Digest (Present to Human):**
   > 1. **Pipeline Mode:** `FULL_SDD | FAST_DELIVERY | BUILD_AND_VERIFY | REFACTOR` (with reason & active stages)
   > 2. **Assets Reused (Section 4.1):** Existing components, services, schemas, or hooks to compose
   > 3. **New Files Created (Section 4.2):** New files with justification why existing assets cannot be reused
   > 4. **Entrypoints, Verification & UI Scope:** Affected sync/async entrypoints, `VERIFICATION_COMMANDS`, and allowed UI elements
   > 5. **Attached Domain Skills & Rules:** `PROJECT_RULES` + `REQUIRED_SKILLS` injected into workers

### Steps 2-5: Worker Dispatch Pipeline

Launch each worker using this canonical command and **end your turn immediately** to await Orca's `worker_done` notification:

```bash
$ORCA_BIN orchestration worker-start \
  --task-title "<Task Title> [Pipeline: ${PIPELINE_DIR}]" \
  --spec-file "${ROLES_DIR}/<playbook>.md" \
  --worktree <worktree_args> \
  --agent "$AGENT" $MODEL_ARGS --json
```

Use the active profile variables loaded via `eval "$("$HELPER" profiles --export)"`:
- **Step 2 (Blind Red Tester P1):** `AGENT="$TESTER_RED_AGENT"`, `MODEL_ARGS="$TESTER_RED_MODEL_ARGS"` (`TESTER_RED_FALLBACK_CHAIN`)
- **Step 3 (Coder):** `AGENT="$SDD_CODER_AGENT"`, `MODEL_ARGS="$SDD_CODER_MODEL_ARGS"` (`SDD_CODER_FALLBACK_CHAIN`)
- **Step 4 (Tester P2 Verify & E2E):** `AGENT="$TESTER_AGENT"`, `MODEL_ARGS="$TESTER_MODEL_ARGS"` (`TESTER_FALLBACK_CHAIN`)
- **Step 5 (Reviewer):** `AGENT="$REVIEWER_AGENT"`, `MODEL_ARGS="$REVIEWER_MODEL_ARGS"` (`REVIEWER_FALLBACK_CHAIN`)

`worker-start` creates `--worktree new-child` directly even when Step 2 was skipped (`FAST_DELIVERY`, `BUILD_AND_VERIFY`, or `REFACTOR`).

**Role Priority & Quota Fallback:**
- Inspect active agent tiers and fallback chains anytime with `"$HELPER" profiles`.
- Users override defaults per session via `ORCA_*` env vars, per repo via `.orca-orchestrator.env`, or globally via `~/.config/orca-orchestrator/profiles.env`.
- If `worker-start`, `worker-show`, or `worker-read --source auto` reports quota/usage-limit exhaustion before the worker writes its handoff (`red-test-baseline.md`, `changes.md`, `test-results.md`, or `review.md`), stop/release the exhausted dispatch (`worker-stop` / `worker-release`) while **keeping `<worktree_handle>`** and **without incrementing `fix_round`**.
- Immediately re-launch that worker on the **same `<worktree_handle>`** using the next `<agent>:<model_args>` entry in its `*_FALLBACK_CHAIN` (`TESTER_RED_FALLBACK_CHAIN`, `SDD_CODER_FALLBACK_CHAIN`, `TESTER_FALLBACK_CHAIN`, or `REVIEWER_FALLBACK_CHAIN`).
- Update `<coder_dispatch_id>` when re-launching Coder, apply the same fallback during **Step 6 (Fix Loop)**, and halt/escalate to the human partner if all tiers in that role's chain exhaust quota.

| Step | Role & Stage | Active Profile | `--task-title` Prefix | `--spec-file` | `--worktree` Arguments | Post-Turn Coordinator Verification |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Step 2** | **Tester P1 (Blind Red)** *(Only in `FULL_SDD`)* | `TESTER_RED_AGENT` | `[Phase 1: Red] Test: <Name>` | `${ROLES_DIR}/tester.md` | `new-child --base-branch <BASE_BRANCH> --name "feat/<slug>"` | Record `<worktree_handle>` and verify `"$HELPER" verify-handoff <slug> red`. |
| **Step 3** | **Coder** | `SDD_CODER_AGENT` | `Implement: <Name>` | `${ROLES_DIR}/coder.md` | `"<worktree_handle>"` *(or `new-child --base-branch <BASE_BRANCH> --name "feat/<slug>"` if Step 2 was skipped)* | Record `<worktree_handle>` & `<coder_dispatch_id>`, verify `coder` handoff. *(In `REFACTOR` with `UI_IMPACT: false`, if `"$HELPER" run-checks all [target_dir]` passes, jump to Step 5; in `BUILD_AND_VERIFY` with `UI_IMPACT: false`, Coordinator may also jump directly to Step 5 if Coder's unit/integration suite covers all ACs).* |
| **Step 4** | **Tester P2 (Verify & E2E)** | `TESTER_AGENT` | `[Phase 2: Verify] Test: <Name>` | `${ROLES_DIR}/tester.md` | `"<worktree_handle>"` | Verify `tester-p2` handoff. **Fast-Fail:** If `STATUS: FAIL`, jump to **Step 6**; if `STATUS: PASS`, go to **Step 5**. |
| **Step 5** | **Reviewer (Audit)** | `REVIEWER_AGENT` | `Review: <Name>` | `${ROLES_DIR}/reviewer.md` | `"<worktree_handle>"` | Verify `reviewer` handoff. If `VERDICT: SHIP`, jump to **Step 7**; otherwise go to **Step 6**. |

### Step 6: Smart Capped Fix Loop (Max 2 Rounds Total)
Triggered when Tester Phase 2 reports `STATUS: FAIL` OR Reviewer issues `NEEDS WORK` / `BLOCK`:
1. Increment `fix_round` (starts at `0`).
   If `fix_round > 2`, **halt immediately**, release active workers, and escalate to the human partner with the diff summary, `test-results.md`, and `review.md`.
2. Forward findings to the existing Coder worker and **end your turn immediately**:
   ```bash
   $ORCA_BIN orchestration send --to "dispatch:<coder_dispatch_id>" \
     --subject "Fix Round <fix_round> Required" \
     --body "Verification failed. Read ${PIPELINE_DIR}/<test-results.md|review.md>: <concise_summary>. Fix the implementation (never alter Tester's Phase 1 tests), run scoped checks, and append Fix Round <fix_round> Updates to ${PIPELINE_DIR}/changes.md."
   ```
3. **Smart Re-Verification Routing (Token Saver):**
   - If triggered by **Tester Phase 2 `STATUS: FAIL`** OR Reviewer set **`RETEST_E2E_REQUIRED: true`**, re-run **Step 4 (Tester Phase 2)** -> **Step 5 (Reviewer)**.
   - If triggered by **Reviewer with `RETEST_E2E_REQUIRED: false`**, run scoped `"$HELPER" run-checks all [target_dir]` (and `anti-tamper` if `FULL_SDD`) and route **directly to Step 5 (Reviewer)** for incremental re-review.

### Step 7: Final Sign-Off, PR Synthesis & Cleanup (Gate 2)
When Reviewer issues `VERDICT: SHIP`:
1. Write `${PIPELINE_DIR}/pr-body.md` synthesizing `spec.md`, `changes.md`, accepted ADRs (`ADR_TARGET_PATH`), `test-results.md`, and `review.md`.
2. Present the diff summary and review verdict to the human partner, including clickable links to `${PIPELINE_DIR}/screenshots/*.png` if `UI_IMPACT: true`, and keep active workers retained until Gate 2 sign-off.
3. **If the user reports a defect during Gate 2 review (No Direct Coordinator Edits):**
   - **Never** modify repository source or test files directly from the Coordinator session.
   - Route the fix back through Step 6 (`send --to "dispatch:<coder_dispatch_id>"` or launch `Coder` on `"<worktree_handle>"`), then re-verify with `Tester P2` (if `UI_IMPACT: true` or behavior changed) and incremental `Reviewer` Mode B before creating/updating the PR/MR.
4. Once the user approves (**Gate 2**), release settled workers via `$ORCA_BIN orchestration worker-release --dispatch "<dispatch_id>"`, guide or create the PR/MR (for example `gh pr create --body-file .pipeline/<feature-slug>/pr-body.md` on GitHub or `glab mr create` on GitLab), and remove the child worktree and `${PIPELINE_DIR}` after merge.
