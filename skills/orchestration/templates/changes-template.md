---
status: IMPLEMENTED
pipeline_mode: FULL_SDD | FAST_DELIVERY | BUILD_AND_VERIFY | REFACTOR
branch: <current-git-branch>
commit: <short-commit-hash | N/A>
adr_materialized: <path/to/adr.md | N/A>
---

## 1. Reused Assets & File Manifest
- **Reused Components/Services:** `<existing assets imported per spec.md 4.1>`
- **Modified/Created Files:**
  - `path/to/file`: (Created | Modified) concise role summary

## 2. Exported Contracts, Entrypoints & UI Hooks
- `<exported signatures, sync/async routes wired, DI interfaces, test/accessibility hooks>`

## 3. Local Verification Status
- **Scoped Verification Command & Result:** `<command> -> PASS`
- **Pre-existing Baseline Issues (Unrelated to Changes):** `NONE | <failing base-branch tests + 1-line proof>`

## 4. Fix Round Updates (If Applicable)
- Round 1 (`<commit-sha>`): `<concise summary of fixes>`
