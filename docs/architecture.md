# Architecture & Harness Engineering Deep Dive

`orca-orchestrator` treats multi-agent coding as a **deterministic systems engineering problem**, not prompt magic.
Language models fail predictably when given unguarded autonomy: they skip exploration, write specifications blind, modify tests to make builds green, burn context re-reading huge files, poll status loops, or break worktrees with invalid symlinks.
Every component in this repository pairs **structured markdown protocol contracts** with **hard shell/git enforcement** inside [pipeline-helper.sh](../skills/orchestration/scripts/pipeline-helper.sh).

---

## 1. Seven Harness Engineering Primitives

### 1.1 Earned Complexity Gate (Preventing Token Multipliers)
Multi-agent orchestration multiplies token usage (4x to 15x compared to a single session) and introduces dispatch latency.
Before spawning Orca workers, the Coordinator must prove at least one condition:
- **Parallel Independent Tracks:** Concurrent execution materially reduces wall-clock latency or keeps each context clean.
- **Context Isolation:** Raw investigation would overflow or pollute a single session's context window.
- **Adversarial Verification / Worktree Isolation:** Separated roles (`Tester -> Coder -> Reviewer` or `Executor -> Critic`) or cross-CLI routing add safety.

Single-file or trivial tasks are explicitly rejected at the Complexity Gate and handled directly.

### 1.2 Progressive Disclosure & Workflow Routing
Loading every role instruction and verification playbook into the Coordinator upfront bloats every turn.
[SKILL.md](../skills/orchestration/SKILL.md) acts solely as a lightweight router (~130 lines), loading **only** the matching workflow playbook:
- `SDD_ENGINEERING` -> [sdd-engineering.md](../skills/orchestration/workflows/sdd-engineering.md)
- `PARALLEL_FANOUT` -> [parallel-fanout.md](../skills/orchestration/workflows/parallel-fanout.md)
- `PRODUCE_AND_VERIFY` -> [produce-verify.md](../skills/orchestration/workflows/produce-verify.md)
- `CUSTOM_DAG` -> [custom-dag.md](../skills/orchestration/workflows/custom-dag.md)

References (`ui-verification.md`, `adr-lifecycle.md`, `harness-compatibility.md`) are loaded on demand only when triggered (`UI_IMPACT: true`, `ADR_REQUIRED: true`, or cross-harness setup).

### 1.3 Explore-Grounded Context & Adaptive Pipeline Modes
To prevent blind specifications **and** eliminate the "double-reading tax" (where both Planner and Coder read the same 1,000 lines independently):
- **`FULL_SDD`:** Coordinator runs `"$HELPER" inventory` plus a disposable read-only exploration subagent that returns a `<= 2KB` digest of `file:L<start>-L<end>` ranges, signatures, and **Current-State Invariants**.
  Coder reads only those slices instead of re-investigating from scratch.
- **`FAST_DELIVERY`:** Keeps spec + Gate 1 + Tester P2 + Reviewer, skipping blind Phase 1 Red authoring for standard CRUD/UI tasks.
- **`BUILD_AND_VERIFY`:** Coordinator runs inventory-only (zero deep reads) and hands clear 2-5 file changes directly to Coder, cutting Coordinator token usage dramatically.
- **`REFACTOR`:** Restructuring under preserved contracts; jumps straight to Reviewer when `UI_IMPACT: false` and scoped checks pass.

### 1.4 Adversarial Blind Red TDD & Git Ancestry `anti-tamper`
In `FULL_SDD`, a single coding agent grading its own tests creates reward hacking.
This pipeline separates authoring and locks test integrity in Git history:

```mermaid
sequenceDiagram
    participant C as Coordinator
    participant T1 as Tester P1 (Blind Red)
    participant D as Coder (Red -> Green)
    participant T2 as Tester P2 (Verify & E2E)
    participant R as Reviewer (Read-Only)

    C->>T1: Dispatch with spec.md + Contracts only
    T1->>T1: Write tests, verify RED, commit RED_COMMIT
    T1-->>C: red-test-baseline.md (STATUS: RED_VERIFIED)
    C->>D: Dispatch on same child worktree
    D->>D: Turn RED tests GREEN, commit CODER_COMMIT
    D-->>C: changes.md (STATUS: IMPLEMENTED)
    C->>T2: Verify + E2E + Anti-Tamper Check
    T2->>T2: verify-handoff anti-tamper RED_COMMIT..HEAD
    alt Tampering Detected
        T2-->>C: STATUS: FAIL (RED_TO_GREEN: TAMPERED)
    else Clean
        T2-->>C: test-results.md (STATUS: PASS)
        C->>R: Adversarial 4-Pillar Audit
        R-->>C: review.md (VERDICT: SHIP | NEEDS WORK | BLOCK)
    end
```

`pipeline-helper.sh verify-handoff <slug> anti-tamper` verifies:
1. `RED_COMMIT` is an ancestor of `HEAD` (prevents history rewrites).
2. No Coder commit between `RED_COMMIT..HEAD` modified any Phase 1 test file.
3. No uncommitted (`git diff` / `git diff --cached`) edits touch Phase 1 test files.
4. When Tester Phase 2 legitimately fixes a harness/false-positive bug in a separate `TEST_COMMIT`, `anti-tamper` auto-excludes `TEST_COMMIT` **only** when distinct from Coder's `COMMIT` and instructs Reviewer to inspect `git show <TEST_COMMIT>` statically.

### 1.5 Deterministic Handoffs & Anti-Empty-Pass Gates
Every stage communicates through structured files inside `${MAIN_ROOT}/.pipeline/<slug>/` rather than sprawling chat transcripts:
- Line-1 machine-checkable headers (`STATUS: ...` / `VERDICT: ...`)
- `verify-handoff spec` halts Gate 1 if any `- [ ]` Open Questions remain or `ADR_REQUIRED: true` lacks `adr-draft.md`.
- `verify-handoff tester-p2` halts if `UI_IMPACT: true` and `${PIPELINE_DIR}/screenshots/*.png` is empty.
- `verify-handoff output` rejects outputs shorter than 4 non-empty lines or claiming `STATUS: DONE` / `VERDICT: APPROVED` without an explicit `Evidence` / `Verification` / `Spot-Checks` / `Citations` section (blocking silent `exit 0` passes on zero matched targets).

### 1.6 CoW Worktree Dependency Bootstrap (No Symlinks, Clean `git status`)
Git worktrees give parallel agents filesystem isolation, but child worktrees lack untracked `.env*`, `node_modules`, `.venv`, and local `.agents/` skills.
Symlinking `node_modules` fails in modern bundlers (Next.js, Turbopack, Metro/Expo) because symlink target resolution escapes the child worktree boundary.
`bootstrap_worktree()` solves this cleanly:
1. Uses Copy-on-Write (`cp --reflink=auto -a`, falling back to `cp -Rp`) so copying dependencies is fast on APFS/Btrfs/XFS without breaking module resolution.
2. Uses `bun install --frozen-lockfile` / `pnpm install --frozen-lockfile --offline` when lockfiles dictate isolated stores.
3. Copies untracked `.env*` (never `.env.example` templates) and merges `.agents`/`.agent` directories.
4. Registers `.pipeline/`, `node_modules`, `.venv`, `.agents/`, and `.env*` inside `.git/info/exclude` (via `git rev-parse --git-common-dir`), keeping `git status --short` and `git add -A` clean across all worktrees without mutating the repository's tracked `.gitignore`.

### 1.7 Asymmetric Multi-CLI Routing & Quota-Safe Fallback
Different model families excel at different SDLC roles (planning/critique vs. high-throughput coding vs. adversarial review).
`config/profiles.env` assigns independent agent/model profiles per role and defines `*_FALLBACK_CHAIN` sequences.
If a worker hits quota/rate-limit exhaustion (`429`, `usage limit`, `insufficient_quota`) before writing its handoff, the Coordinator releases the stalled dispatch, preserves the child worktree, **does not increment `fix_round`**, and resumes on the next agent tier.

---

## 2. Coordinator Isolation & Capped Fix Loops

- **Coordinator Never Edits Deliverables Directly:** Even after Reviewer approves (`Gate 2`), any user-reported defect routes back through `Coder -> Tester/Reviewer` inside the worktree so tests, types, and audits remain synchronized.
- **Smart Re-Verification (`RETEST_E2E_REQUIRED`):** When Reviewer requests minor non-behavioral fixes (`RETEST_E2E_REQUIRED: false`), Coordinator runs scoped static checks + `anti-tamper` and returns directly to incremental Reviewer Mode B instead of paying for a full E2E pass.
- **Hard Cap (`Max 2 Rounds`):** If Tester/Reviewer fails more than 2 fix rounds, the loop halts and escalates to the human partner with concrete diagnostics instead of thrashing indefinitely.
