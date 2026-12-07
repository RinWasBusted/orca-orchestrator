# Specification: <Feature Title / Refactor / Bugfix Description>

- **FEATURE_SLUG:** `<feature-slug>`
- **SHARED_PIPELINE_PATH:** `<absolute-pipeline-dir>`
- **PIPELINE_MODE:** `FULL_SDD | FAST_DELIVERY | BUILD_AND_VERIFY | REFACTOR`
- **TDD_RED_PHASE:** `required | skip`
- **GATE_1_MODE:** `require_approval | auto_if_no_open_questions`
- **UI_IMPACT:** `true | false`
- **SCREENSHOTS_REQUIRED:** `true | false` <!-- Set false if UI_IMPACT is false, or for headless component libraries / environments without browser E2E -->
- **PROJECT_RULES:** `<auto-detected rule files (e.g. AGENTS.md, CLAUDE.md) | NONE>`
- **REQUIRED_SKILLS:** `<comma-separated resolved capability/verify skill paths | NONE>`
- **ADR_REQUIRED:** `true | false` <!-- Only evaluate if repo uses ADRs or architectural impact warrants one and ADR capability is available -->
- **ADR_TARGET_PATH:** `<path/to/adr.md | N/A>`
- **RELEVANT_ADRS:** `NONE`
- **BASE_BRANCH:** `<auto-detected from inventory>`
- **TARGET_BRANCH:** `feat/<feature-slug>`
- **VERIFICATION_COMMANDS:** `"$HELPER" run-checks all <target_dir> | <custom scoped command>`

---

## 1. OPEN QUESTIONS & BLOCKING GATES (Gate 1 Prerequisite)
<!-- Pipeline MUST HALT at Gate 1 if any item remains unchecked (- [ ]). If none, write: NONE - Ready for Gate 1 Approval -->
- [ ] Question 1: <Ambiguity, missing requirement, or architectural trade-off>

---

## 2. Overview & User Stories
- **Context & Objectives:** <1-2 sentences explaining what problem this solves and why.>
- **User Story / Refactor Goal:** As a `<role>`, I want to `<action>`, so that `<outcome>`.

---

## 3. Testable Acceptance Criteria / Behavioral Invariants (Given/When/Then)
- **AC 1 (Happy Path / Preserved Invariant):** Given `<state>`, When `<action>`, Then `<observable outcome/status/UI>`.
- **AC 2 (Edge / Boundary Case):** Given `<boundary condition>`, When `<action>`, Then `<expected handling>`.
- **AC 3 (Failure / Rejection Path):** Given `<invalid input or unauthorized state>`, When `<action>`, Then `<expected error/rejection>`.

---

## 4. Reuse Inventory & Target File Map
- **4.1 Existing Components, Hooks, Services & Utilities to Reuse (`MUST Reuse - DO NOT Recreate`):**
  - `<path/to/ComponentOrService>`: <Use existing `<Symbol>` instead of building a duplicate>
- **4.2 Implementation Files to Create (Require Justification):**
  - `<path/to/NewFile>`: **Why new file is needed:** <Explain why existing assets in 4.1 cannot be composed or extended>
  - *(If `ADR_REQUIRED: true`)* `<ADR_TARGET_PATH>`: Materialize from `adr-draft.md` (`Status: Accepted`)
- **4.3 Implementation Files to Modify (Include `:L<start>-L<end>` & Current-State Invariants):**
  - `<path/to/ExistingFile>:L<start>-L<end>`: <Exact scope of modification, target symbols, and verified current behavior/gotchas>
- **4.4 Test & Fixture Files:**
  - `<path/to/unit-or-integration-test>`: <Unit / Property / Regression tests>
  - `<path/to/e2e-test>`: <E2E tests if applicable>
- **4.5 Reference Pattern & Contract Files (Include `:L<start>-L<end>` Ranges):**
  - `<path/to/contract-or-pattern-file>:L<start>-L<end>`: <Contract schemas, DTOs, or conventions to follow>

---

## 5. Technical Contracts, Affected Entrypoints, Invariants & DI Seams
- **Affected Entrypoints (Parity Contract):** `<List all sync/async routes, jobs, CLI commands, or UI screens that must carry this change>`
- **Current-State Invariants & Patch Grounding:** `<Concise bullets of verified existing behaviors or edge traps (or "Discover in Coder step" if BUILD_AND_VERIFY)>`
```<language>
// Exact exported function signatures, DTO/schema definitions, and DI boundary interfaces (ports)
```
- **Test Factories / Seed Entrypoints:** `<e.g., tests/factories/... or None>`

---

## 5.5 UI & Verification Contract (Required if `UI_IMPACT: true`)
- **Platform & Attached UI Skill:** `<Web / Mobile / Desktop + attached capability skill path if any>`
- **Allowed UI Elements (Minimal Surface):** <List ONLY the inputs, actions, and states required by Section 3 ACs>.
- **Test & Accessibility Hooks:**
  | UI Element / Interaction | Selector / Test Hook | Accessible Role / Label | Expected Behavior |
  | :--- | :--- | :--- | :--- |
  | `<Submit button>` | `<selector or test-id>` | `button` / `"Save"` | `<Triggers submit & loading state>` |
- **Visual States to Verify (If `SCREENSHOTS_REQUIRED: true`):** `01` Primary viewport, `02` Secondary/responsive viewport, `03` Interactive/modal state, `04` Empty/error state.

---

## 6. Constraints, Security & Error Handling
- **Security & Authorization:** <Authn/RBAC rules, input validation, data protection>
- **Environment & Runtime Parity:** <Required env keys, network/CORS rules, or N/A>

---

## 7. Out of Scope & Pre-existing Baseline Notes
- **Out of Scope (Strict Boundaries):** <Explicit modules, schemas, or refactors that Coder must not touch>
- **Pre-existing Baseline Issues (Out of Scope):** `NONE | <Known failing tests on base branch so workers do not re-investigate>`
