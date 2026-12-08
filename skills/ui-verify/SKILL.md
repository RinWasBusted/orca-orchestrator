---
name: ui-verify
description: >-
  Portable UI/UX shift-left guardrails, browser E2E execution, programmatic DOM geometry checks,
  and multi-viewport visual verification rubric. Works standalone or composed by multi-agent workflows.
---

# UI/UX Verification & Visual Guardrails Skill

Use this skill whenever frontend/UI components, screens, layouts, or styles are created or modified.
Both implementers (Shift-Left checklist) and verifiers (E2E + visual audit) share this contract so UI defects are prevented before commit.

---

## 1. Platform & Tool Auto-Detection

Inspect project manifests before running UI checks:
1. **Mobile Apps (React Native / Expo / Flutter / Native):**
   - If a dedicated mobile verification skill (such as `rn-testing`) is attached or available in the user's capabilities, defer mobile-specific viewport/emulator rules to it.
   - Do not penalize mobile apps for desktop-width layouts or missing web `npm run build` scripts.
2. **Web Apps (Detect E2E Runner Dynamically):**
   - Check `package.json` / config files for **Playwright** (`playwright.config.*`), **Cypress** (`cypress.config.*`), **Vitest Browser**, or **Storybook** and use the repository's existing test runner and selector convention (`data-testid`, `data-cy`, or accessible roles).
   - If the repository is a headless UI library or lacks browser binaries in this environment, focus on unit/DOM/a11y tests and document why screenshot capture was skipped.

---

## 2. Shift-Left UI Implementation Checklist

Before committing UI changes, enforce these 5 rules:
1. **Reuse Before Creating:** Compose existing design-system primitives, layout components, and theme tokens rather than building duplicate wrappers or hardcoded values.
2. **Minimal UI Surface (YAGNI):** Render only the controls, fields, and states required by the task/spec. Avoid unrequested summary cards, decorative banners, or extra badges.
3. **Stable Test & Accessibility Hooks:** Attach accessible roles/labels and any selector hooks required by the spec or repo convention so E2E tests remain stable.
4. **Responsive Overflow Protection:** Ensure narrow/mobile viewports do not trigger unintended horizontal overflow (`scrollWidth > clientWidth`) by using responsive flex/grid wrapping (`min-w-0`, `max-w-full`, wrap rules).
5. **Zero Raw State Leaks & Text Hygiene:** Guard dynamic values against `undefined`, `null`, `NaN`, `[object Object]`, or raw untranslated i18n keys, and ensure multilingual text, diacritics, and long strings wrap or truncate cleanly without clipping.

---

## 3. Automated E2E & DOM Geometry Guardrails

1. Run the project's scoped E2E command (saving verbose logs into `${PIPELINE_DIR}/logs/` when orchestrated, or a unique temp log file when standalone).
2. Where browser E2E is available (e.g. Playwright), embed programmatic geometry checks across primary and responsive viewports (default Web: Desktop `1440x900` and Mobile `390x844`, or project-defined breakpoints):
   ```typescript
   // 1. Unintended horizontal overflow
   const hasOverflow = await page.evaluate(
     () => document.documentElement.scrollWidth > document.documentElement.clientWidth
   );
   expect(hasOverflow, 'Unintended horizontal scroll overflow').toBe(false);

   // 2. Broken images
   const brokenImages = await page.evaluate(() =>
     Array.from(document.querySelectorAll('img'))
       .filter((img) => !img.complete || img.naturalWidth === 0)
       .map((img) => img.src)
   );
   expect(brokenImages, 'Broken images detected').toEqual([]);
   ```
3. Clean up transient runner report directories before committing test files.

---

## 4. Multi-Viewport Screenshot Capture & 5-Point Visual Rubric

1. **Capture Screenshots:** Wait for network idle and fonts ready, ensure `${PIPELINE_DIR}/screenshots/` exists (`mkdir -p "${PIPELINE_DIR}/screenshots"` when orchestrated), then save PNGs into `${PIPELINE_DIR}/screenshots/` (or a local artifact folder when standalone):
   - `01-primary-default.png` (primary viewport, e.g. Desktop `1440x900`)
   - `02-responsive-default.png` (responsive viewport, e.g. Mobile `390x844`)
   - `03-interactive-state.png` (modal/form/active interaction)
   - `04-empty-or-error-state.png` (empty/loading/error feedback)
   When invoked inside an orchestrated pipeline, this skill's `scripts/pipeline-hook.sh` owns `UI_IMPACT` Gate 1 warnings and `tester-p2` screenshot enforcement.
2. **Visual Inspection (When Multimodal Image Reading Is Available):**
   Evaluate each screenshot against the **5-Point Visual Rubric**:
   1. **Layout & Boundaries:** Zero overlapping text, clipped buttons, or edge/safe-area collisions.
   2. **Responsive Adaptation:** Clean stacking on narrow widths and balanced density on wide screens.
   3. **Typography, Contrast & Hit Targets:** Legible contrast, clean multilingual/diacritic rendering, adequate mobile touch targets (`>= 44x44px`).
   4. **Zero Raw Data Leaks:** No visible `undefined`, `null`, `NaN`, `[object Object]`, or raw i18n keys.
   5. **Visual Polish & Minimalism:** Consistent spacing/radii and zero unrequested UI bloat.
3. **Text-Only Harness Fallback:** If the active agent cannot view images directly, verify via DOM geometry assertions, accessibility tree snapshots, and automated E2E checks, and note that visual review requires human spot-checking.
