# Recovery, Helper Safety & Cleanup Playbooks

Read this reference when a Phase Orchestrator stalls, hits quota exhaustion, leaves overlapping writers, accumulates stale worktrees, or when resuming an interrupted multi-phase program.

---

## 1. Helper-Preserving Takeover on Quota Exhaustion (`HTTP 429`)

When a Phase Orchestrator hits rate-limit or quota exhaustion mid-phase, its child worker(s) (for example, Tester or Coder running on a different model tier) may still be healthy and actively finishing useful work.
Stopping the parent dispatch blindly can terminate those live children and throw away completed work.

### Safe Recovery Sequence

1. **Inspect before stopping:**
   Read the parent's latest status and check for active child dispatches or recent artifact timestamps in `${PIPELINE_DIR}`:
   ```bash
   $ORCA_BIN orchestration worker-show --dispatch "<parent_dispatch_id>"
   $ORCA_BIN orchestration worker-read --dispatch "<parent_dispatch_id>" --source auto
   ls -lt "${PIPELINE_DIR}/outputs/" "${PIPELINE_DIR}/tasks/" 2>/dev/null
   ```
2. **Wait for live helpers to settle:**
   If a child helper worker is still running and writing its report (or running tests), let it finish and persist its artifact to disk instead of killing the parent.
   Only proceed to step 3 once all healthy child workers have settled.
3. **Check the preserved child worktree:**
   Inspect `git -C "<child_worktree_path>" status` and `git -C "<child_worktree_path>" log --oneline "<INTEGRATION_BRANCH>..HEAD"` so you know exact progress without guessing.
4. **Resume from the exact remaining stage:**
   - Do **not** reset or delete the child worktree if valid commits or artifacts exist.
   - If fallback tiers are allowed by the user's quota policy, launch a replacement orchestrator or direct remaining stage worker using the next tier (`eval "$("$HELPER" resolve-role orchestrator --tier <n>)"`) pointed at the preserved worktree.
   - If the user chose `strict-model` mode, pause cleanly, summarize exact completed stages and preserved worktree path, and wait for user instructions.
5. **Release the exhausted parent only after helpers are done:**
   Once all child helpers are settled and any replacement has been briefed, release the stalled parent dispatch cleanly.

---

## 2. Single-Writer Deduplication

During recovery or rapid retries, it is easy to accidentally launch a second fix worker onto a child worktree that already has a live writer.
Two concurrent writers silently overwrite files, corrupt diffs, and invalidate test runs.

### Deduplication Check

1. Before dispatching any retry or takeover worker on `<phase-branch>`, list all active dispatches associated with that run/worktree.
2. If an older writer dispatch is still active (even if thought stalled), verify its state:
   - If it is making valid progress, keep it and cancel the duplicate dispatch.
   - If it is hung or superseded, stop the superseded dispatch **first** and confirm it has terminated before launching or unblocking the replacement writer.
3. Inspect `git -C "<child_worktree_path>" status` and `git diff` after deduplicating to ensure no partial/conflicting edits from the stopped writer remain.

---

## 3. Strict-Model vs Fallback Quota Routing

Respect the quota policy agreed during upfront alignment:

- **Fallback Allowed:**
  Query the ordered tier list with `"$HELPER" role-chain orchestrator`.
  Resolve the next available tier with `eval "$("$HELPER" resolve-role orchestrator --tier <next>)"`.
  Record the tier switch and reason in `${PIPELINE_DIR}/program-plan.md` so the final report accurately reflects which profile executed each phase.
- **Strict-Model Halt:**
  Do **not** silently fall back to a cheaper or different model family.
  Report the failing phase, exhausted tier/error, active worktree path, and preserved artifact paths, then pause until the user confirms whether to wait, switch models, or take over manually.

---

## 4. Post-Merge Worktree & Branch Sweep

If earlier phases were merged without removing their child worktrees or local branches, run a safe sweep before starting new work:

1. **List all worktrees and branches:**
   ```bash
   git worktree list
   git branch --list
   ```
2. **Verify merge ancestry before removing any branch or worktree:**
   Never delete a branch that is not confirmed merged into `<INTEGRATION_BRANCH>` unless the user explicitly asks to discard it:
   ```bash
   git merge-base --is-ancestor "<phase-branch>" "<INTEGRATION_BRANCH>" && echo "SAFE_TO_REMOVE" || echo "UNMERGED"
   ```
3. **Remove verified-merged child worktrees and branches:**
   ```bash
   $ORCA_BIN worktree rm --worktree "branch:<phase-branch>" --delete-branch --force
   ```
   Or with plain Git if the runtime lacks `worktree rm`:
   ```bash
   git worktree remove "<worktree_path>"
   git branch -d "<phase-branch>"
   ```
4. **Prune stale metadata and confirm:**
   ```bash
   git worktree prune
   git worktree list
   ```
   Only the main repository worktree (plus any currently active unmerged phase worktrees) should remain.

---

## 5. Resuming an Interrupted Multi-Phase Program

When resuming after a restart, rate-limit reset, or context compaction:

1. Read `${PIPELINE_DIR}/program-plan.md` to review planned phases, recorded merge SHAs, and notes.
2. Reconcile the ledger against real Git state (trust Git over stale notes):
   ```bash
   git status --short
   git log --oneline -n 20 "<INTEGRATION_BRANCH>"
   git worktree list
   ```
3. For any phase marked `running` or `failed`:
   - If its branch is already merged (`git merge-base --is-ancestor`), finish verification/cleanup and mark it `merged`.
   - If its child worktree still has unmerged commits/artifacts, inspect them and resume that phase from its remaining stage (do not overwrite or re-branch from scratch).
4. Re-ground the next pending phase spec against the current HEAD of `<INTEGRATION_BRANCH>` and continue the Section 6 loop.
