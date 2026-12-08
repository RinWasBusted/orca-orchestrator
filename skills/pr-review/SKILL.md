---
name: pr-review
description: >-
  Comprehensive pull request and code review skill.
  Evaluates correctness, security, performance, architecture, and test rigor using a 5-axis framework and strict severity taxonomy.
  Use when reviewing PRs, inspecting git diffs, or evaluating branch merge readiness.
---

# Pull Request & Code Review Skill

## Overview
This skill guides an AI agent through an objective, evidence-based source code review (for Pull Requests or local Git diffs).
It applies a 5-axis review standard and integrates cleanly with an orchestrated SDD pipeline when invoked alongside `orchestration`.

---

## Boundary & Precedence Rule (Avoid Conflicts with SDD Playbook)

To prevent conflicts between **this skill** and **`roles/reviewer.md` inside an orchestrated SDD pipeline**:

1. **Inside an Orchestrated SDD Pipeline (`${PIPELINE_DIR}` / compiled spec exists):**
   - **`roles/reviewer.md` is authoritative.**
   - Follow its strictly read-only audit rules, verify against `spec.md`, spot-check `${PIPELINE_DIR}/screenshots/` (when `UI_IMPACT: true`), and write the mandatory handoff to `${PIPELINE_DIR}/review.md` using `review-template.md` (`verdict: SHIP | NEEDS WORK | BLOCK` YAML frontmatter preferred, legacy Line-1 `VERDICT:` also accepted).
2. **Standalone / Ad-Hoc PR Review:**
   - Apply the full workflow below to inspect a GitHub/GitLab PR (`gh pr diff` / `glab mr diff`) or local branch diff (`git diff main...HEAD`) and report findings directly to the user.

---

## The 5-Axis Review Framework

1. **Correctness & Edge Cases:**
   - Does the implementation satisfy all stated requirements?
   - Check boundary conditions: `null`/`undefined`, empty arrays or strings, negative numbers, off-by-one errors, and async race conditions.
2. **Security & Data Safety:**
   - Audit for OWASP risks: SQL injection, XSS, SSRF, command injection, and missing authn/authz or IDOR checks.
   - Ensure zero leaked secrets, API keys, tokens, or sensitive PII in code or logs.
3. **Test Rigor & Integrity:**
   - Does new logic ship with meaningful unit or integration tests?
   - Watch for fake coverage: reject tests that mock away core business logic, leave `test.skip`/`.only`, or rely on empty assertions.
4. **Architecture & Readability:**
   - Does the diff respect the repository's existing directory structure, patterns, and module boundaries?
   - Avoid over-engineering and single-use abstractions.
5. **Performance & Resource Management:**
   - Catch N+1 database queries, avoidable quadratic loops, and unnecessary UI re-renders.
   - Verify connections, file handles, timers, and event listeners are cleaned up, and avoid blocking synchronous I/O on hot paths.

---

## Severity Taxonomy & Anti-Nitpick Rule

Every finding MUST be tagged with one severity level:

- **`[BLOCKER]` (Blocks Merge - `REQUEST CHANGES`):**
  Critical security vulnerabilities, data loss risks, broken API/build contracts, or direct violations of core requirements.
- **`[MAJOR]` (Must Fix - `REQUEST CHANGES`):**
  Business-logic defects, missing critical error handling, untested new logic branches, or type-safety bypasses (`as any`, `@ts-ignore`).
- **`[NIT]` (Optional Polish - Allows `APPROVED`):**
  Variable naming, minor comments, or stylistic preferences.
  > **Anti-Nitpick Rule:** NEVER reject a PR (`REQUEST CHANGES`) when only `[NIT]` items remain.
  > Only block a merge when at least one `[BLOCKER]` or `[MAJOR]` defect is verified.

---

## Standalone Review Execution Steps

1. **Collect Diff & Context:**
   - For a Pull Request:
     ```bash
     gh pr view <PR_NUMBER>
     gh pr diff <PR_NUMBER>
     ```
   - For a local Git branch:
     ```bash
     git status --short
     git diff main...HEAD
     ```
2. **Load Project Standards:**
   - Skim `AGENTS.md`, `CLAUDE.md`, `CONTRIBUTING.md`, or linter/`tsconfig` rules if present.
3. **Multi-Axis Analysis:**
   - Inspect every modified file across the 5 axes above.
   - Provide concrete, actionable replacement snippets for every `[BLOCKER]` and `[MAJOR]` finding.
4. **Return Structured Review Output:**

```markdown
## PR Review Summary

**Verdict:** [APPROVED | REQUEST CHANGES]
**Overview:** <2-3 sentence summary of the changes and merge readiness>

### Detailed Findings
- `[BLOCKER | MAJOR | NIT]` `path/to/file.ext:line`
  - **Issue:** <Concise, exact defect description>
  - **Suggested Fix:**
    ```diff
    - old code
    + fixed code
    ```

### Evaluation Checklist
- [ ] Spec / Business Logic
- [ ] Security & Privacy
- [ ] Test Suite & Coverage
- [ ] Architecture & Standards
- [ ] Performance
```
