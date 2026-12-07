---
status: PASS | FAIL
timestamp: <ISO-8601>
red_commit: <short-commit-hash | N/A>
test_commit: <short-commit-hash | N/A>
red_to_green: VERIFIED | SKIPPED | TAMPERED
---

## 1. Acceptance Criteria & Entrypoint Coverage Matrix
- `[PASS/FAIL]` AC 1 / Entrypoint: `<Description>` - Verified by `<test-file>:<test-name>`

## 2. Test Suite Execution Summary
- Phase 1 Test Integrity (Untouched by Coder): `<PASS | FAIL | N/A>`
- Scoped Unit/Integration Tests: `<Command> -> X passed, Y failed`
- E2E / Attached Verification Harness: `<Summary & evidence paths | N/A>`
- Typecheck / Lint / Build: `<PASS | FAIL | N/A>`
- Pre-existing Baseline Issues (Out of Scope): `NONE | <inherited or newly documented>`

## 3. Runtime & UI Verification Evidence (If Applicable)
- Runtime / Smoke Check: `<PASS | FAIL | N/A>`
- Visual / Screenshot Inspection (`${PIPELINE_DIR}/screenshots/`): `<PASS | FAIL | N/A>`

## 4. Actionable Failure Diagnostics (If status: FAIL)
- **Failure 1:** `<file:line>` - Expected `<X>`, received `<Y>`. Root cause: `<concise diagnosis for Coder>`.
