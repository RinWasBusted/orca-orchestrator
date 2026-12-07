---
status: RED_VERIFIED | RED_SKIPPED
timestamp: <ISO-8601>
red_commit: <short-commit-hash>
---

## 1. AC-to-Test Mapping (Pre-Implementation)
- AC 1: `<test-file>:<test-name>` - Expected RED failure observed

## 2. Red Execution Evidence
- Command: `<scoped-test-command>`
- Result: Failed as expected before implementation (`<1-line failure reason>`)
- Pre-existing Baseline Failures Observed: `NONE | <unrelated failing base tests>`
- Deferred to Phase 2 (Runtime/UI): `<E2E / Visual / Smoke | None>`
