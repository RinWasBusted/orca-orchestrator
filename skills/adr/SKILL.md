---
name: adr
description: >-
  Architecture Decision Record (ADR) lifecycle protocol for drafting, accepting, indexing, superseding,
  and auditing architectural decisions. Works standalone in single-agent sessions or composed by multi-agent workflows.
---

# Architecture Decision Record (ADR) Lifecycle Skill

Use this skill whenever a change introduces or alters system architecture, or when auditing compliance with active ADRs.

---

## 1. ADR Trigger Matrix

Create a new ADR **ONLY** when the change alters one or more of the following:
1. **Structure:** System-wide patterns, modular boundaries, state architecture, or event/queue topology.
2. **NFRs & Security:** Auth/RBAC model, caching/consistency model, fault-tolerance, or compliance constraints.
3. **Dependencies:** Adding a core third-party library/SDK/SaaS or replacing a foundational dependency.
4. **Interfaces & Data:** Public API contracts, inter-service protocols (REST/GraphQL/gRPC/WebSocket), or core DB schema paradigms.
5. **Construction & Superseding:** Selecting primary storage/infrastructure/tooling OR superseding an existing ADR.

---

## 2. Discovering Existing ADRs (Zero Hardcoded Paths)

1. Check for existing ADR directories in the repository in order:
   - `docs/adr/`
   - `adr/`
   - `docs/architecture/decisions/`
   - If none exist and a new ADR is warranted, default to `docs/adr/`.
2. Scan the ADR index (`README.md` inside the ADR directory, if present) first; read only ADRs directly constraining the affected subsystem.
3. **Worktree-Safe Naming:** Follow the repository's existing naming pattern (`NNNN-<slug>.md` if sequential numbering is already used); otherwise use `YYYYMMDD-<adr-slug>.md` to avoid numbering collisions across parallel branches/worktrees.

---

## 3. Drafting, Materializing & Superseding

### Drafting (`Status: Proposed`)
- Base the draft on `templates/adr-template.md` relative to this `SKILL.md` directory.
- Document considered options, explicit rejection reasons (so future sessions do not re-propose rejected options), trade-offs, and concrete **Architectural Invariants**.
- When invoked inside an orchestrated pipeline (`PIPELINE_DIR` set), save the draft to `${PIPELINE_DIR}/adr-draft.md` for Gate 1 review (verified automatically by this skill's `scripts/pipeline-hook.sh`); when standalone, present the proposal for approval before committing.
- During orchestration `inventory`, `scripts/pipeline-hook.sh` surfaces existing ADR files automatically without coupling ADR discovery into `orchestration` core.

### Materializing (`Status: Accepted`)
1. Write the approved ADR to the target path (`<adr-dir>/<filename>.md`) with `Status` updated from `Proposed` to `Accepted`.
2. If the repository maintains an ADR index (`<adr-dir>/README.md`), add or update a concise entry matching its existing table/list format (default: `Date/ID | Title | Status | Summary`).
3. If `Supersedes` references an older ADR, update **only** that older ADR's `Status` line to `Superseded by [<new-file>](<new-file>)` without altering its historical body.

---

## 4. Compliance & Audit Rules

- **Anti-Silent-Drift:** Never unilaterally introduce a new core dependency, alter DB/auth/API protocols, or violate an active ADR. Halt and escalate if implementation reveals a blocker requiring an architectural shift.
- **Verification:** Include tests or static checks for verifiable Architectural Invariants (module boundaries, forbidden dependencies, NFR constraints).
- **Review:** Violating an active ADR invariant or introducing an unapproved architectural shift is a `[BLOCKER]`; forgetting to commit an approved ADR or leaving its status as `Proposed` is a `[MAJOR]`.
