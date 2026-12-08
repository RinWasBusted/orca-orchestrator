---
mode: SDD_ENGINEERING
workspace_default: new-child
summary: Software features, APIs, UI/mobile screens, refactors, or verified bugfixes targeting a Git branch/PR
---

# Workflow: SDD Software Engineering (v4.0 - Modular & Config-Driven)

Use this workflow when `WORKFLOW_MODE` is **`SDD_ENGINEERING`** (features, APIs, UI/mobile screens, refactors, or verified bugfixes inside a Git repository).
It decouples work across **Explore -> Spec -> (Tester Red) -> Coder -> Tester Verify -> Reviewer** via `${PIPELINE_DIR}/` handoffs and Git worktree isolation.

---

## 1. Adaptive Pipeline Modes

Select `PIPELINE_MODE` in `spec.md` during Step 1 based on task complexity (defaulting to `${DEFAULT_SDD_MODE}` from config) and confirm it at Gate 1:

| `PIPELINE_MODE` | When to Use | `TDD_RED_PHASE` | Active Worker Sequence | Context Profile |
| :--- | :--- | :---: | :--- | :--- |
| **`FULL_SDD`** | New domain logic, state machines, security/concurrency/payment flows, multi-module APIs/contracts | `required` | `Explore -> Spec + Gate 1 -> Tester P1 (Red) -> Coder (Red->Green) -> Tester P2 (Verify) -> Reviewer -> Gate 2` | Maximum rigor; Explore isolates deep reads from Coordinator |
| **`FAST_DELIVERY`** | Standard UI screens/components, CRUD, medium features needing upfront spec + contract alignment | `skip` | `Explore / Slice -> Spec + Gate 1 -> Coder (Code + Unit Tests) -> Tester P2 (Verify) -> Reviewer -> Gate 2` | ~25-35% fewer tokens (skips blind Red phase) |
| **`BUILD_AND_VERIFY`** | Well-scoped 2-5 file features or localized bugfixes where prompt/brief is already clear | `skip` | `Inventory-Only Brief + Gate 1 -> Coder (Reads once, Plans & Implements + Tests) -> Tester P2 (If UI/E2E) -> Reviewer -> Gate 2` | ~45-55% fewer tokens (eliminates double-reading) |
| **`REFACTOR`** | Restructuring existing components/services/modules while preserving external behavior | `skip` | `Explore / Slice -> Spec + Gate 1 -> Coder (Refactor + Keep Tests Green) -> Tester P2 (If UI) -> Reviewer -> Gate 2` *(Jump to Reviewer if `UI_IMPACT: false` and scoped checks pass)* | ~40-50% fewer tokens |

---

## 2. Pipeline Topology & Handoff Contract

```mermaid
flowchart LR
    A["Request"] --> B["1. Explore + Spec"]
    B -->|"spec.md + 5-Point Digest"| G1{"Gate 1: Spec Approval"}
    G1 -->|"FULL_SDD"| T1["2. Tester P1: Blind Red"]
    G1 -->|"FAST_DELIVERY / BUILD_AND_VERIFY / REFACTOR"| C["3. Coder: Reuse-First"]
    T1 -->|"red-test-baseline.md"| C
    C -->|"changes.md"| T2["4. Tester P2: Verify"]
    T2 -->|"STATUS: FAIL (Fast-Fail)"| C
    T2 -->|"STATUS: PASS"| E["5. Reviewer"]
    E -->|"VERDICT: SHIP"| G2{"Gate 2: Sign-off & Ship"}
    E -.->|"NEEDS WORK / BLOCK (Capped Fix Loop)"| C
    G2 -.->|"User Defect Found"| C
```

Before starting any downstream stage, run `"$HELPER" verify-handoff <feature-slug> <stage>` to verify the upstream artifact (supports both YAML frontmatter and Line-1 status headers):

| Stage | Role | Playbook | Deliverable & Required Status |
| :--- | :--- | :--- | :--- |
| **1. Plan** | **Planner** (Coordinator) | This workflow | `spec.md` (+ `adr-draft.md` if `ADR_REQUIRED: true`) -> **Gate 1** |
| **2. Red** | **Tester (Phase 1)** *(Only in `FULL_SDD`)* | `roles/tester.md` | `red-test-baseline.md` (`STATUS: RED_VERIFIED\|RED_SKIPPED`) |
| **3. Code** | **Coder** | `roles/coder.md` | `changes.md` (`STATUS: IMPLEMENTED`) |
| **4. Verify** | **Tester (Phase 2)** | `roles/tester.md` | `test-results.md` (`STATUS: PASS\|FAIL`) + `screenshots/*.png` *(if `UI_IMPACT: true` and `SCREENSHOTS_REQUIRED != false`)* |
| **5. Audit** | **Reviewer** | `roles/reviewer.md` | `review.md` (`VERDICT: SHIP\|NEEDS WORK\|BLOCK` + `RETEST_E2E_REQUIRED: true\|false`) -> **Gate 2** |

---

## 3. Context Efficiency & Capability Composition

1. **Explore-Grounded Discovery (No Blind Specs, No Coordinator Bloat):**
   - Never read full 200+ line source files into persistent Coordinator context.
   - In **`FULL_SDD` / `FAST_DELIVERY` / `REFACTOR`:** Run `"$HELPER" inventory` and inspect deep function bodies using the isolated exploration strategy from `${HARNESS_ADAPTER_FILE}`, returning concise `file:L<start>-L<end>` ranges and **Current-State Invariants**.
   - In **`BUILD_AND_VERIFY`:** Run `"$HELPER" inventory` ONLY (zero deep source reads) and let `Coder` read target files once.
2. **Workflow-Owned Per-Stage Skill Routing (Zero Guessing, Zero Bloat):**
   - Populate `PROJECT_RULES` from repo convention files detected by `inventory` (`AGENTS.md`, `CLAUDE.md`, `CONTRIBUTING.md`, etc.) plus any global `POLICY_OVERLAYS`.
   - Do **not** dump one flat list of every skill onto every worker; use the explicit per-stage `--skill` wiring in the **Steps 2-5** table below so each stage loads only the capabilities it needs (`adr`, `ui_web` / `ui_mobile`, `e2e_web`, `code_review`, project `verify-*`, and `ship` at Gate 2).
   - Record the resolved stage skills (including any project-local `verify-*` skill detected by `inventory`) in `spec.md` `REQUIRED_SKILLS` for Gate 1 visibility.
   - `render-spec --skill` resolves each capability slot dynamically via `config.json` and degrades gracefully (`[OPTIONAL - NOT INSTALLED]`) when an optional skill pack is not installed.
3. **Scoped Checks:** Populate `VERIFICATION_COMMANDS` using `"$HELPER" run-checks all [target_dir]` or the repo's exact scoped test command rather than unrelated full-monorepo suites.

---

## 4. Step-by-Step Execution Lifecycle

### Step 1: Explore, Inventory & Planning (Planner -> Gate 1)
1. Run `eval "$("$HELPER" init <feature-slug>)"` and `"$HELPER" inventory`.
   Record auto-detected `BASE_BRANCH` (and `PR_PROVIDER` surfaced by `ship`'s inventory hook when installed).
   If `MAIN_ROOT` is dirty or on a different branch than `BASE_BRANCH`, create the child worktree first or inspect via `git show <BASE_BRANCH>:...` / isolated explorer.
2. **Deep Grounding:** Gather exact signatures, `Affected Entrypoints` (sync and async), `:L<start>-L<end>` ranges, and **Current-State Invariants** (skip deep reads in `BUILD_AND_VERIFY`).
3. **Evaluate Architectural Impact:** Only if `adr`'s inventory hook found existing ADRs OR the change alters system architecture/auth/core dependencies/public schemas AND `${CAP_ADR}` is available, load `${CAP_ADR}` to evaluate `ADR_REQUIRED` and draft `adr-draft.md` when needed (`adr`'s `pipeline-hook.sh` owns Gate 1 `adr-draft.md` checks). Otherwise set `ADR_REQUIRED: false`.
4. Draft `${PIPELINE_DIR}/spec.md` from `${TEMPLATES_DIR}/spec-template.md`, setting `GATE_1_MODE` to `${GATE_1_DEFAULT}` (unless explicitly overridden by the user), `UI_IMPACT`, `SCREENSHOTS_REQUIRED` (set `false` for headless component libraries or environments without browser E2E), `PROJECT_RULES`, `REQUIRED_SKILLS`, and `VERIFICATION_COMMANDS`.
5. Run `"$HELPER" verify-handoff <feature-slug> spec`, present the **Gate 1 Review Digest**, and wait for explicit human approval (unless `GATE_1_MODE` is `auto_if_no_open_questions` with zero unresolved `- [ ]` items):
   > **Gate 1 Review Digest (Present to Human):**
   > 1. **Pipeline Mode:** `FULL_SDD | FAST_DELIVERY | BUILD_AND_VERIFY | REFACTOR` (with reason & active stages)
   > 2. **Assets Reused (Section 4.1):** Existing components, services, schemas, or utilities to compose
   > 3. **New Files Created (Section 4.2):** New files with justification
   > 4. **Entrypoints, Verification & UI Scope:** Affected entrypoints, `VERIFICATION_COMMANDS`, and UI scope
   > 5. **Attached Skills & Rules:** `PROJECT_RULES` + `REQUIRED_SKILLS` injected into workers

### Steps 2-5: Worker Dispatch Pipeline

Resolve each stage's role via `eval "$("$HELPER" resolve-role "<config-role>")"`, compile one self-contained worker spec via `"$HELPER" render-spec` (inlining the role contract, stage constraints, resolved `REQUIRED_SKILLS`, and canonical report template from `${TEMPLATES_DIR}/`), and launch/wait according to `${RUNTIME_ADAPTER_FILE}` and `WAKEUP_MODE` in `${HARNESS_ADAPTER_FILE}`:

```bash
eval "$("$HELPER" resolve-role "<config-role>")"
SPEC_FILE="$("$HELPER" render-spec "<slug>" "<stage-id>" \
  --role "<role>" \
  --skill "<skills-for-stage>" \
  --input "<stage-inputs>" \
  --output "<output-file>" \
  --template "<report-template>" \
  --constraint "<stage-constraints>")"
# Dispatch SPEC_FILE via ${RUNTIME_ADAPTER_FILE} using $AGENT, $MODEL_ARGS, <worktree_args>,
# and title "<Task Title> [Pipeline: ${PIPELINE_DIR}] [Helper: ${HELPER}]".
```

**Config-Driven Role Profiles & Quota Fallback:**
- Resolve primary or fallback `AGENT` / `MODEL_ARGS` via `"$HELPER" resolve-role <role> --tier <n>` (`tester_red`, `sdd_coder`, `tester`, `reviewer`; unset roles inherit from `coder`/`tester`/`worker` automatically).
- On quota/rate-limit exhaustion before handoff is written, release the stalled dispatch via `${RUNTIME_ADAPTER_FILE}` while **keeping `<worktree_handle>`** and **without incrementing `fix_round`**, advance `--tier`, and re-launch.
- Update `<coder_dispatch_id>` when re-launching Coder, and escalate to the user if all configured tiers exhaust quota.
- Note: `adr`, `ui-verify`/`rn-testing`, and `ship` own their domain hooks (`scripts/pipeline-hook.sh` for `adr-draft.md` and screenshot checks); `verify-handoff` executes them automatically when attached.

| Step | Stage (`stage-id`) | Config Role | `--role` / `--template` | `--output` | Explicit `--skill` Wiring & Key `--constraint` | `--worktree` Arguments | Post-Turn Verification |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Step 2** | **Tester P1** (`tester-red`, `FULL_SDD` only) | `tester_red` | `tester` / `red-test-baseline` | `red-test-baseline.md` | **Skills:** `adr` *(if `ADR_REQUIRED: true`)*, else `NONE`. **Constraint:** `BLIND_RED: read only spec.md, ADRs, and contracts` | `new-child --base-branch <BASE_BRANCH> --name "feat/<slug>"` | Record `<worktree_handle>`, verify `red`. |
| **Step 3** | **Coder** (`coder`) | `sdd_coder` | `coder` / `changes` | `changes.md` | **Skills:** `adr` *(if `ADR_REQUIRED: true`)*; `ui_web` or `ui_mobile` *(if `UI_IMPACT: true`)*. **Constraint:** `ANTI_TAMPER: never edit Phase 1 tests` *(if `FULL_SDD`)* | `"<worktree_handle>"` *(or `new-child` if Step 2 skipped)* | Record `<worktree_handle>` & `<coder_dispatch_id>`, verify `coder`. *(May jump to Step 5 in `REFACTOR` / `BUILD_AND_VERIFY` with `UI_IMPACT: false` if checks pass).* |
| **Step 4** | **Tester P2** (`tester-verify`) | `tester` | `tester` / `test-results` | `test-results.md` | **Skills:** project `verify-*` *(if detected)*; `ui_web` or `ui_mobile` + `e2e_web` *(if `UI_IMPACT: true`)*. **Constraint:** run `anti-tamper` first *(if `FULL_SDD`)* | `"<worktree_handle>"` | Verify `tester-p2`. **Fast-Fail:** `FAIL` -> **Step 6**; `PASS` -> **Step 5**. |
| **Step 5** | **Reviewer** (`reviewer`) | `reviewer` | `reviewer` / `review` | `review.md` | **Skills:** `code_review`; `adr` *(if `ADR_REQUIRED: true`)*. **Constraint:** `READ_ONLY: never modify repo files` | `"<worktree_handle>"` | Verify `reviewer`. `SHIP` -> **Step 7**; otherwise **Step 6**. |

### Step 6: Smart Capped Fix Loop (Max `${MAX_FIX_ROUNDS}` Rounds)
Triggered when Tester Phase 2 reports `STATUS: FAIL` OR Reviewer issues `NEEDS WORK` / `BLOCK`:
1. Increment `fix_round` (starts at `0`).
   If `fix_round > MAX_FIX_ROUNDS`, **halt immediately**, release active workers, and escalate to the human partner with the diff summary, `test-results.md`, and `review.md`.
2. Forward findings to the existing Coder worker via `${RUNTIME_ADAPTER_FILE}` (subject `"Fix Round <fix_round> Required"`, instructing Coder to read `${PIPELINE_DIR}/<test-results.md|review.md>`, fix the implementation without altering Phase 1 tests, run scoped checks, and append `## Fix Round <fix_round> Updates` to `${PIPELINE_DIR}/changes.md`) and wait per `WAKEUP_MODE`.
3. **Smart Re-Verification Routing:**
   - If triggered by **Tester Phase 2 `STATUS: FAIL`** OR Reviewer set **`RETEST_E2E_REQUIRED: true`**, re-run **Step 4 (Tester Phase 2)** -> **Step 5 (Reviewer)**.
   - If triggered by **Reviewer with `RETEST_E2E_REQUIRED: false`**, run scoped `"$HELPER" run-checks all [target_dir]` (and `anti-tamper` if `FULL_SDD`) and route **directly to Step 5 (Reviewer)** for incremental re-review.

### Step 7: Final Sign-Off, Shipping & Cleanup (Gate 2)
When Reviewer issues `VERDICT: SHIP`:
1. Write `${PIPELINE_DIR}/pr-body.md` synthesizing `spec.md`, `changes.md`, accepted ADRs (if any), `test-results.md`, and `review.md`.
2. Present the diff summary and review verdict to the human partner (including clickable links to `${PIPELINE_DIR}/screenshots/*.png` if captured), and retain active workers until Gate 2 approval (unless `GATE_2_DEFAULT` is `auto_if_ship`).
3. **If the user reports a defect during Gate 2 review:**
   - When `ALLOW_COORDINATOR_HOTFIX` is `false` (default), route the fix back through Step 6 (`Coder` -> `Tester P2` if needed -> incremental `Reviewer`).
   - When `ALLOW_COORDINATOR_HOTFIX` is `true`, trivial single-line polish may be applied directly with a scoped re-check; behavioral defects still route through Step 6.
4. Once approved (**Gate 2**):
   - Release settled workers via `${RUNTIME_ADAPTER_FILE}`.
   - If `${CAP_SHIP}` is installed, follow `${CAP_SHIP}` (`ship`'s `scripts/pipeline-hook.sh detect-provider` resolves `PR_PROVIDER`) to create the PR/MR and clean up the worktree and `${PIPELINE_DIR}` after merge.
   - Otherwise, guide the user to open a PR/MR using `${PIPELINE_DIR}/pr-body.md` and clean up the worktree after merge.
