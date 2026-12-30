---
name: meta-orchestration
description: >-
  Hierarchical 2-tier Program Coordinator that decomposes large multi-domain epics into ordered, self-contained phases,
  dispatches each phase to an autonomous Phase Orchestrator running the orchestration skill on an isolated child Git worktree,
  verifies and merges phases sequentially via --no-ff, enforces immediate post-merge worktree and branch cleanup,
  and handles quota-exhaustion and helper-safe recovery.
  Make sure to use this skill whenever a task spans multiple coupled layers or domains, requires breaking a large refactor,
  migration, or multi-item audit/review report into sequenced phases, involves spawning multiple orchestrator agents
  on separate branches/worktrees, or calls for autonomous overnight multi-phase delivery, even if the user does not explicitly
  say "meta-orchestration".
---

# Meta-Orchestration Protocol (2-Tier Program Coordinator)

This skill governs how a **Program Coordinator** drives a large, multi-phase engineering initiative from start to finish by orchestrating **Phase Orchestrator** agents on top of the core [orchestration](../orchestration/SKILL.md) skill.
Instead of cramming an entire epic into one context window or one tangled branch, the Program Coordinator sequences small, contract-bounded phases, delegates each phase to an autonomous Phase Orchestrator in its own child worktree, verifies and merges each phase onto the integration branch, and cleans up immediately before starting the next phase.

---

## 1. Scope Gate (When to Use Meta-Orchestration)

Pick the lightest coordination layer that keeps context focused and diffs auditable:

- **Direct Execution:** 1 to 2 files or a single isolated fix.
  No orchestrator overhead needed.
- **Single `orchestration` Run:** One cohesive feature, bugfix, or refactor that fits cleanly inside one feature branch/PR and one `Tester -> Coder -> Reviewer` loop.
- **`meta-orchestration` (This Skill):** Three or more coupled layers or workstreams (for example: schema/contracts -> backend workers -> API -> frontend shell -> feature pages -> polish/E2E), a multi-item audit or UX review report spanning separate subsystems, or any epic whose combined implementation would cause context rot, drift, or unreviewable diffs inside a single orchestrator session.

Why phase boundaries matter: a single orchestrator reading and verifying a sprawling epic accumulates stale assumptions, merges unrelated regressions together, and burns context re-reading earlier edits.
Sequencing self-contained phases gives every Phase Orchestrator a fresh context window anchored to the exact merged state of the integration branch.

---

## 2. Bootstrap, Config & Role Resolution

Locate `pipeline-helper.sh` dynamically relative to this `SKILL.md` (prefer sibling `../orchestration/scripts/pipeline-helper.sh`, never hardcode personal install directories), then load config and adapters:

```bash
# Resolve HELPER relative to the sibling orchestration skill directory
HELPER="<path-to-orchestration-skill-dir>/scripts/pipeline-helper.sh"
eval "$("$HELPER" config-env)"
```

- **Missing-Config Handshake:** If `CONFIG_MISSING` is `1`, do not invent model IDs or fallback chains.
  Inform the user and recommend running the standalone **`/setup`** skill first.
- **Load Host & Runtime Adapters:** Read `${HARNESS_ADAPTER_FILE}` (`adapters/antigravity.md` or `adapters/generic.md`) for host waiting (`WAKEUP_MODE`) and exploration rules, and read `${RUNTIME_ADAPTER_FILE}` (currently `runtimes/orca.md`) for worker dispatch verbs.
- **Resolve Phase Orchestrator Profile:** Resolve the configured `orchestrator` role via `resolve-role`, unless the user explicitly specifies a model/agent override for the run:
  ```bash
  eval "$("$HELPER" resolve-role orchestrator)"
  ```
  When `roles.orchestrator` is omitted from `config.json`, `resolve-role` inherits `reviewer -> worker` automatically.
  Keep model IDs strictly inside `~/.config/orchestration/config.json` or explicit user instructions; never hardcode vendor model names into phase specs.
- **Read Autonomy Prefix:** Check `${AUTONOMY_PREFIX}` (from `workflow.autonomy_prefix` in `config.json`, e.g., `/goal` on harnesses that support autonomous goal directives).
  Apply it only when configured or requested by the user.
- **Initialize Program Pipeline Dir:** Run `eval "$("$HELPER" init <program-slug>)"` to create `${PIPELINE_DIR}` (`outputs/`, `tasks/`, `logs/`), and create `${PIPELINE_DIR}/phases/` for staged phase specs.

---

## 3. Upfront Alignment & Program Ledger

Before launching Phase 1, align once with the user on four decisions (skip any already answered in the prompt):

1. **Target Integration Branch:** Confirm the exact branch name (for example, `main`, `develop`, or an active refactor branch) that every phase branches from and merges back into.
2. **Ordered Phase Breakdown & Dependencies:** Present the proposed phase table (title, scope, dependencies, expected verification checks).
3. **Model & Quota Policy:** Confirm which role profile powers Phase Orchestrators and what happens on quota exhaustion (`strict-model` halt and wait for user direction vs automatic fallback through `role-chain orchestrator`).
4. **Autonomy & Gate Policy:** Confirm whether each Phase Orchestrator should pass internal Gate 1 and Gate 2 autonomously once tests pass and Reviewer returns `SHIP`, and whether to prepend `${AUTONOMY_PREFIX}` to Phase Orchestrators and inner workers.

Record the approved plan in `${PIPELINE_DIR}/program-plan.md` and keep it updated after every phase transition:

| Phase | Branch | Dispatch ID | Status | Merge SHA | Verification | Cleanup |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| 1. `<slug>` | `<phase-branch>` | `<id>` | `pending\|running\|merged\|failed` | `<sha>` | `<summary>` | `pending\|done` |

Why keep a ledger: if a multi-hour run is interrupted by rate limits, restarts, or context compaction, the ledger plus `git log` and `git worktree list` let you resume cleanly at the exact next phase without redoing or skipping work.

---

## 4. Phase Decomposition & Contract-First Sequencing

Break the epic into 2 to 8 right-sized phases, each small enough for a single Phase Orchestrator to complete, verify, and review in one focused session:

1. **Order Bottom-Up (Contract-First):**
   `Schemas / Contracts -> Backend Workers / Services -> API Endpoints -> Frontend Shell / Shared Primitives -> Frontend Features -> Cross-Layer Polish / E2E`.
   Stabilizing contracts and schemas first prevents downstream phases from guessing payloads or inventing incompatible mocks.
2. **Keep Every Phase Buildable & Testable:**
   Each phase must leave the integration branch green (guardrails, unit tests, typecheck/lint/build) on its own.
   Avoid splitting a breaking signature change across two separate phases unless a temporary compatibility shim keeps Phase `N` green.
3. **Default to Sequential Execution for Coupled Layers:**
   Run phases strictly sequentially whenever Phase `N+1` reads files, schemas, or APIs touched by Phase `N`.
   Only run a parallel wave of two Phase Orchestrators when their write scopes, contracts, and test targets are provably disjoint.
4. **Separate Unrelated Polish:**
   Group visual tweaks, icon/logo work, or documentation hygiene into a dedicated polish phase rather than mixing them into schema or pipeline-logic phases.

---

## 5. Pre-Staged Self-Contained Phase Specs

Always re-ground the Phase `N` spec against the **just-merged** integration branch immediately before launching Phase `N`.
Never pre-write final specs for Phase `N+1` before Phase `N` has merged, because upstream commits may rename files, adjust contracts, or introduce helper utilities that Phase `N+1` must reuse.

Use [templates/phase-spec-template.md](./templates/phase-spec-template.md) and write each spec to `${PIPELINE_DIR}/phases/phase-<N>-<slug>.md`.
Every phase spec must be self-contained and specify:

- **Context & Upstream State:** Exact integration branch name, latest merged SHA, and key files/contracts added or changed by prior phases.
- **Autonomy Directive:** Optional `${AUTONOMY_PREFIX}` (instructing both the Phase Orchestrator and any inner workers it spawns to apply it) and explicit instruction to execute via the `orchestration` skill.
- **Objective, Deliverables & Non-Goals:** Concrete acceptance criteria and explicit boundaries to prevent scope creep into later phases.
- **Internal Gate Policy:** When autonomous execution is approved, instruct the Phase Orchestrator to auto-approve internal Gate 1 (once spec has zero open questions) and Gate 2 (once scoped tests pass and Reviewer returns `SHIP`).
- **Verification Commands:** Exact repo-specific commands (guardrails, unit/integration tests, typecheck, lint, build) required before handoff.
- **Strict Git Ownership Boundary:** The Phase Orchestrator commits cleanly on `<phase-branch>` inside its assigned child worktree, writes its handoff report to `${PIPELINE_DIR}/outputs/phase-<N>-handoff.md`, and **never** merges into `<INTEGRATION_BRANCH>`, pushes to remote, or deletes its own worktree.

---

## 6. Per-Phase Execution Loop

Execute these five steps strictly in order for every phase.
Do not launch Phase `N+1` until Phase `N` has passed merge verification and cleanup.

### Step 6.1: Dispatch Phase Orchestrator on Isolated Child Worktree
Ensure the main integration worktree has a clean `git status` and sits on `<INTEGRATION_BRANCH>`.
Launch the Phase Orchestrator using `${RUNTIME_ADAPTER_FILE}` on a fresh child worktree branched from `<INTEGRATION_BRANCH>`:

```bash
$ORCA_BIN orchestration worker-start \
  --task-title "[Phase <N>] <Title> [Pipeline: ${PIPELINE_DIR}] [Helper: ${HELPER}]" \
  --spec-file "${PIPELINE_DIR}/phases/phase-<N>-<slug>.md" \
  --worktree new-child --base-branch "<INTEGRATION_BRANCH>" --name "<phase-branch>" \
  --agent "$AGENT" $MODEL_ARGS --json
```

Record the returned dispatch ID, branch name, and status `running` in `${PIPELINE_DIR}/program-plan.md`.

### Step 6.2: Wait Using `WAKEUP_MODE`
Follow `${HARNESS_ADAPTER_FILE}`:
- **`reactive`:** End your turn immediately after launching the Phase Orchestrator and wait for the completion wakeup notification.
  If your harness offers a wakeup-cancelled safety timer, you may set one long watchdog timer (for example, 20 to 45 minutes with early cancellation on any incoming message) to catch silent stalls.
  Never run tight polling loops or shell `sleep` commands.
- **`poll`:** Check status periodically at `POLL_INTERVAL_SEC` using the runtime status verb (`$ORCA_BIN orchestration check --run "$RUN_ID"` or `worker-show`).
- **`manual`:** Report the dispatch ID and branch to the user and wait to resume.

### Step 6.3: Verify Child Branch & Handoff Before Merging
When the Phase Orchestrator settles:
1. Check its handoff file (`${PIPELINE_DIR}/outputs/phase-<N>-handoff.md`) and worker output.
2. Confirm commits exist on `<phase-branch>` ahead of `<INTEGRATION_BRANCH>` and touch only scoped files:
   ```bash
   git log --oneline "<INTEGRATION_BRANCH>..<phase-branch>"
   git diff --stat "<INTEGRATION_BRANCH>..<phase-branch>"
   ```
3. Verify the child worktree has no leftover uncommitted modifications intended for the merge.
4. If the phase failed verification, hit quota exhaustion, or left uncommitted partial work, follow Section 7 before proceeding.

### Step 6.4: Merge (`--no-ff`) & Run Integration Verification
From the main integration worktree (never inside the child worktree):
1. Confirm `git branch --show-current` matches `<INTEGRATION_BRANCH>` and `git status --short` is clean.
2. Merge preserving phase history:
   ```bash
   git merge --no-ff "<phase-branch>" -m "feat(<scope>): merge phase <N> - <concise title>"
   ```
   (Adjust commit type prefix to match the phase and repo conventions; never add agent co-author trailers.)
3. Run the phase's verification commands (plus any repo guardrail checks) **on the merged integration branch**.
   Why verify after merge: even a clean Git merge can interact badly with upstream files or missed untracked assumptions.
4. If integration verification fails, diagnose immediately; fix small merge conflicts/wiring errors cleanly or dispatch a targeted follow-up fix before moving on.

### Step 6.5: Mandatory Immediate Cleanup (Gate Before Phase `N+1`)
Complete cleanup **before** dispatching Phase `N+1`:
1. Confirm `<phase-branch>` is an ancestor of `<INTEGRATION_BRANCH>`:
   ```bash
   git merge-base --is-ancestor "<phase-branch>" "<INTEGRATION_BRANCH>"
   ```
2. Release the settled Phase Orchestrator dispatch (and verify no child helper dispatches remain live):
   ```bash
   $ORCA_BIN orchestration worker-release --dispatch "<dispatch_id>"
   ```
3. Delete the merged child worktree AND local phase branch immediately:
   ```bash
   $ORCA_BIN worktree rm --worktree "branch:<phase-branch>" --delete-branch --force
   ```
   (If the runtime lacks `worktree rm`, run `git worktree remove "<worktree_path>" && git branch -d "<phase-branch>"`.)
4. Update `${PIPELINE_DIR}/program-plan.md` with merge SHA, verification result, and `Cleanup: done`.

Why enforce cleanup right after every phase: deferring worktree deletion across phases accumulates orphaned checkouts, consumes disk space, confuses future `git worktree list` inspections, and leaks stale assumptions into later audits.

---

## 7. Quota Resilience, Helper Safety & Failure Recovery

Three invariants prevent catastrophic lost work during autonomous multi-phase runs:

1. **Helper-Preserving Takeover (Never Kill a Live Parent Blindly):**
   Stopping a parent Phase Orchestrator while one of its inner helper workers (such as Tester or Coder) is still active can terminate that child helper mid-flight and discard its work.
   When a Phase Orchestrator stalls or hits `HTTP 429` / quota exhaustion, inspect active child dispatches first, wait for live helpers to settle and persist their artifacts, and only then release the parent or take over routing remaining stages on the preserved child worktree.
2. **Single-Writer Deduplication:**
   Before spawning any recovery or fix-round worker onto an existing child worktree, confirm no prior writer dispatch is still active on that same worktree.
   Concurrent writers silently overwrite edits and corrupt diffs.
3. **Honor the User's Quota Policy:**
   If the user requested `strict-model` execution, pause and escalate when quota is exhausted rather than silently downgrading models.
   If fallback tiers are authorized, advance through `eval "$("$HELPER" resolve-role orchestrator --tier <n>)"` preserving the child worktree without resetting progress.

Read [references/recovery-and-cleanup.md](./references/recovery-and-cleanup.md) whenever a phase hits quota exhaustion, stalls mid-run, leaves overlapping writers, accumulates stale worktrees, or needs to resume after interruption.

---

## 8. End-of-Program Final Verification & Handoff

Once the final phase merges and cleans up:

1. Run the **full cross-layer verification suite** on `<INTEGRATION_BRANCH>` (guardrails, backend/unit/integration tests, typecheck, lint, build, and any requested E2E checks).
2. Confirm clean repository state:
   ```bash
   git status --short
   git worktree list
   ```
   Verify only the main worktree remains (zero leftover phase worktrees) and no stray untracked artifacts remain.
3. Mark all phases completed in `${PIPELINE_DIR}/program-plan.md`.
4. Present a concise final report covering:
   - Integration branch and ordered table of merged phase SHAs.
   - Final verification command outcomes.
   - Any deferred follow-ups, pre-existing failures outside scope, or known limitations.
5. Do **not** push to remote or open a PR unless the user explicitly requested it (when requested, delegate to `/ship` or push cleanly per user instructions).
