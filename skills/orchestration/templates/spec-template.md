# Specification: <Feature Title / Refactor / Bugfix Description>

- **FEATURE_SLUG:** `<feature-slug>`
- **SHARED_PIPELINE_PATH:** `<absolute-path-to-main-root>/.pipeline/<feature-slug>`
- **PIPELINE_MODE:** `FULL_SDD | FAST_DELIVERY | BUILD_AND_VERIFY | REFACTOR` <!-- FULL_SDD: complex logic/APIs (Tester P1 Red); FAST_DELIVERY: standard UI/CRUD (skips Red); BUILD_AND_VERIFY: clear 2-5 file scope (Coordinator inventory-only, Coder reads & plans once); REFACTOR: preserve behavior -->
- **TDD_RED_PHASE:** `required | skip` <!-- Default 'required' for FULL_SDD; set 'skip' for FAST_DELIVERY, BUILD_AND_VERIFY, and REFACTOR -->
- **GATE_1_MODE:** `require_approval | auto_if_no_open_questions` <!-- Default 'require_approval'; use 'auto_if_no_open_questions' only when explicitly authorized by user/brief -->
- **UI_IMPACT:** `true | false` <!-- Set true if any frontend/mobile UI component, screen, or styling is created/modified -->
- **PROJECT_RULES:** `AGENTS.md | CLAUDE.md | CONTRIBUTING.md | NONE` <!-- Repo convention files all workers must read first -->
- **REQUIRED_SKILLS:** `NONE` <!-- Or comma-separated skill paths workers must load; attach any project-local verify-*/SKILL.md detected by inventory, plus UI/testing skills when UI_IMPACT: true -->
- **ADR_REQUIRED:** `true | false` <!-- See references/adr-lifecycle.md; if true, draft .pipeline/<feature-slug>/adr-draft.md -->
- **ADR_TARGET_PATH:** `docs/adr/<YYYYMMDD-or-NNNN>-<adr-slug>.md | N/A`
- **RELEVANT_ADRS:** `NONE` <!-- Or list active ADR paths constraining this feature -->
- **BASE_BRANCH:** `main`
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
  - `<path/to/ComponentOrService>`: <Use existing `<Symbol>` instead of building a custom helper or component>
- **4.2 Implementation Files to Create (Require Justification):**
  - `<path/to/NewFile>`: **Why new file is needed:** <Explain why existing assets in 4.1 cannot simply be composed or extended>
  - *(If `ADR_REQUIRED: true`)* `<ADR_TARGET_PATH>`: Materialize from `adr-draft.md` (`Status: Accepted`)
- **4.3 Implementation Files to Modify (Include `:L<start>-L<end>` & Current-State Invariants):**
  - `<path/to/ExistingFile>:L<start>-L<end>`: <Exact scope of modification, target symbols, and existing behavior/gotcha discovered by Explore so Coder does not re-diagnose from scratch>
- **4.4 Test & Fixture Files (Owned by Tester in `FULL_SDD`; Co-authored/Updated in `FAST_DELIVERY`, `BUILD_AND_VERIFY` & `REFACTOR`):**
  - `<tests/unit/feature.test>`: <Unit / Property / Regression tests>
  - `<e2e/feature.spec>`: <Playwright/Maestro E2E tests if `UI_IMPACT: true`>
- **4.5 Reference Pattern & Contract Files (Include `:L<start>-L<end>` Ranges):**
  - `<path/to/contract-or-pattern-file>:L<start>-L<end>`: <Contract schemas, DTOs, or conventions to follow>

---

## 5. Technical Contracts, Affected Entrypoints, Invariants & DI Seams
- **Affected Entrypoints (Parity Contract):** `<List all sync/async routes, background runs, jobs, CLI commands, or UI screens that must carry this change>`
- **Current-State Invariants & Patch Grounding:** `<Concise bullets of verified existing behaviors, repository parity rules, or edge traps inside target functions (or "Discover in Coder step" if BUILD_AND_VERIFY)>`
```<typescript|python|go|rust|csharp>
// Exact exported function signatures, DTO/schema definitions, and DI boundary interfaces (ports)
```
- **Test Factories / Seed Entrypoints:** `<e.g., tests/factories/user.factory.ts or None>`

---

## 5.5 Visual, UX & Anti-Bloat Specifications (Required if `UI_IMPACT: true`)
- **Target Viewports:** Web: Desktop `1440x900` & Mobile `390x844` | React Native/Expo (`rn-testing`): Mobile `390x844` & Tablet `768x1024` (Desktop excluded).
- **UI Minimalism & Anti-Bloat Contract (YAGNI):**
  - **Allowed UI Elements:** <List ONLY the exact inputs, buttons, and text blocks required by Section 3 ACs>.
  - **Forbidden UI Bloat:** Do NOT add unrequested summary cards, decorative headers/subtitles, extra badges/icons, redundant wrapper containers, or custom inline styles where existing theme tokens/components apply.
- **`data-testid` & Accessibility Role Contract:**
  | UI Element / Interaction | `data-testid` | Accessible Role / Label | Expected Behavior |
  | :--- | :--- | :--- | :--- |
  | `<Submit button>` | `<feature>-submit-btn` | `button` / `"Save"` | `<Triggers submit & loading state>` |
- **Visual States to Capture:** `01` Default primary viewport, `02` Default secondary viewport, `03` Interactive/modal/form state, `04` Empty/error/feedback state.

---

## 6. Constraints, Security & Error Handling
- **Security & Authorization:** <Authn/RBAC rules, input validation, data protection>
- **Environment & Network Parity:** <Required `.env.example` keys, CORS `OPTIONS` constraints>

---

## 7. Out of Scope & Pre-existing Baseline Notes
- **Out of Scope (Strict Boundaries):** <Explicit components, schemas, or refactors that Coder must not touch>
- **Pre-existing Baseline Issues (Out of Scope):** `NONE | <Known failing tests on base branch so workers do not re-investigate>`
