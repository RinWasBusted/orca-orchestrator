# Architecture Decision Record (ADR) Lifecycle Protocol

Read this reference when evaluating architectural impact in **Step 1 (Planner)**, or when **`ADR_REQUIRED: true` / `RELEVANT_ADRS != NONE`** in `spec.md`.
Throughout this document, `${ADR_DIR}` resolves from configuration (default `docs/adr`, or the repository's existing `docs/decisions` / `adr` folder).

---

## 1. Planner: ADR Trigger Matrix & Drafting (Step 1)

Set `ADR_REQUIRED: true` in `spec.md` **ONLY** if the feature introduces or changes any of the following (otherwise set `ADR_REQUIRED: false`):
1. **Structure:** System-wide patterns, modular boundaries, state architecture, or event/queue topology.
2. **NFRs & Security:** Auth/RBAC model, caching/consistency model, fault-tolerance, or compliance constraints.
3. **Dependencies:** Adding a core third-party library/SDK/SaaS or replacing a foundational dependency.
4. **Interfaces & Data:** Public API contracts, inter-service protocols (REST/GraphQL/gRPC/WebSocket), or core DB schema paradigms.
5. **Construction & Superseding:** Selecting primary storage/infrastructure/tooling OR superseding an existing ADR.

### Progressive ADR Discovery & Drafting
- Scan `${ADR_DIR}/README.md` (or the repository's ADR index) first; read only ADRs directly constraining the target subsystem and list them in `RELEVANT_ADRS` of `spec.md`.
- **Worktree-Safe Naming:** Follow existing repo convention (`${ADR_DIR}/NNNN-*.md` if present); otherwise use `${ADR_DIR}/YYYYMMDD-<adr-slug>.md` to prevent numbering collisions across parallel worktrees.
- When `ADR_REQUIRED: true`, copy `${SKILL_DIR}/templates/adr-template.md` to `${PIPELINE_DIR}/adr-draft.md` with `Status: Proposed`, documenting considered options, explicit rejection reasons, trade-offs, and verifiable Architectural Invariants.
  Present options at **Gate 1**.

---

## 2. Coder: Materializing Approved ADRs & Anti-Silent-Drift (Step 3)

- **When `ADR_REQUIRED: true` in `spec.md`:**
  1. Read `${PIPELINE_DIR}/adr-draft.md` (halt if missing).
  2. Write the ADR to `ADR_TARGET_PATH` with `Status` updated from `Proposed` to `Accepted`.
  3. Add/update a single concise row in `${ADR_DIR}/README.md` (`Date/ID | Title | Status | Summary`).
  4. If `Supersedes` references an older ADR, update ONLY that older ADR's `Status` line to `Superseded by [<new-file>](<new-file>)` without altering its historical body.
- **Anti-Silent-Drift (All Tasks):** Never unilaterally introduce a new core dependency, alter DB/auth/API protocols, or violate an active ADR in `RELEVANT_ADRS`.
  If implementation reveals a blocker requiring an architectural shift, **HALT** and escalate to the Coordinator to update `spec.md` / draft an ADR for Gate 1 approval.

---

## 3. Tester & Reviewer: ADR Compliance Audit (Steps 2, 4, 5)

- **Tester:** If `RELEVANT_ADRS != NONE` or `ADR_REQUIRED: true`, include tests/checks for verifiable Architectural Invariants (module boundaries, forbidden dependencies, NFR constraints).
- **Reviewer:**
  - Verify code adheres to all invariants in `RELEVANT_ADRS` (violating an active ADR or introducing an unapproved architectural shift/core dependency is a `[BLOCKER]`).
  - If `ADR_REQUIRED: true`, verify `ADR_TARGET_PATH` is committed in the branch diff with `Status: Accepted`, indexed in `${ADR_DIR}/README.md`, and properly updates any superseded ADR (`[MAJOR]` if missing or still `Proposed`).
