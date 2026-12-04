# UI/UX Guardrails, E2E & Multimodal Visual Verification

Read this reference **whenever `UI_IMPACT: true` in `spec.md`** (or when frontend/mobile UI files are modified).
Both **Coder** (Shift-Left implementation) and **Tester / Reviewer** (Verification) use this single source of truth so UI defects are prevented before commit rather than caught in costly Fix Loops.

---

## 1. Platform Routing: Web vs. React Native / Expo

Check `package.json` / `app.json` first:
- **React Native / Expo Mobile Projects:**
  - **Coder, Tester & Reviewer:** Load the companion `rn-testing` skill if installed (sibling `${SKILL_DIR}/../rn-testing/SKILL.md` or `.agents`/`.claude`/`.codex` skill directories).
  - **Viewports:** Test strictly across **Mobile (`390x844`)** and **Tablet (`768x1024`)** viewports ONLY (Desktop `1440x900` is strictly excluded).
    Route hardware-dependent features (Camera, BLE, Sensors, Native AI/SQLite) to Maestro (`flow.yaml` via ADB).
- **Standard Web / Full-Stack Projects:** Test across **Desktop (`1440x900`)** and **Mobile (`390x844`)** viewports (Sections 3 & 4 below).

---

## 2. Shift-Left UI & Mobile Checklist for Coder (Preventing Fix Loops)

Before committing any `UI_IMPACT: true` implementation, **Coder must enforce all 6 rules**:
1. **Reuse Before Creating:** Compose existing primitives from `spec.md` Section 4.1 (`Button`, `Card`, `Modal`, `Input`, `EmptyState`, theme tokens) instead of creating duplicate components or deep custom wrapper `<div>`/`<View>` trees.
2. **Minimal UI Surface (Zero Bloat):** Render **only** the fields, buttons, and states specified in `spec.md` Acceptance Criteria.
   Never invent unrequested summary cards, decorative banners, extra badges, or redundant headers.
3. **Exact `data-testid` & Accessibility Hooks:** Attach every `data-testid` and `role`/`aria-label` (or `testID`/`accessibilityRole` on React Native) defined in `spec.md` Section 5.5 so Tester's E2E selectors never fail on missing anchors.
4. **Zero Horizontal Overflow on `390px` Width:** Use responsive flex/grid wrapping (`flex-wrap`, `min-w-0`, `max-w-full`) so mobile (`390x844`) never triggers `scrollWidth > clientWidth`.
5. **Zero Raw State Leaks:** Guard all dynamic text/numbers against `undefined`, `null`, `NaN`, `[object Object]`, or raw untranslated i18n keys, and ensure multi-script and diacritic text does not clip (`numberOfLines`).
6. **React Native Specific Hygiene (If Mobile App):**
   - Wrap screens in `SafeAreaView` or `useSafeAreaInsets` (no content clipped by notch/home indicator).
   - Ensure interactive touch targets (`Pressable`/`TouchableOpacity`) have at least `44x44px` hit area (`min-h-[44px] min-w-[44px]` or `hitSlop`).
   - Memoize `renderItem` / `keyExtractor` and avoid inline object/function literals inside `FlatList` / `FlashList`.
   - Never write `if (Platform.OS === 'web')` hacks solely to bypass mobile layout or feature constraints.

---

## 3. Web Playwright E2E & Automated DOM Geometry Guardrails (Tester Phase 2)

1. Author/execute headless Playwright specs (`e2e/*.spec.ts`) targeting the `data-testid` and ARIA Role Contract from `spec.md` Section 5.5 (`getByTestId`, `getByRole`):
   ```bash
   npx playwright test > /tmp/e2e.log 2>&1 || tail -n 40 /tmp/e2e.log
   ```
2. **Programmatic Layout Guardrails:** Embed DOM geometry assertions across both Desktop (`1440x900`) and Mobile (`390x844`) viewports:
   ```typescript
   // 1. Unintended horizontal page overflow
   const hasOverflow = await page.evaluate(() =>
     document.documentElement.scrollWidth > document.documentElement.clientWidth
   );
   expect(hasOverflow, 'Page has unintended horizontal scroll overflow').toBe(false);

   // 2. Broken images or icons
   const brokenImages = await page.evaluate(() =>
     Array.from(document.querySelectorAll('img'))
       .filter(img => !img.complete || img.naturalWidth === 0)
       .map(img => img.src)
   );
   expect(brokenImages, 'Broken images detected').toEqual([]);
   ```

---

## 4. Multi-Viewport Screenshot Capture & 5-Point Visual Rubric (Tester & Reviewer)

1. **Capture Screenshots (`${PIPELINE_DIR}/screenshots/`):**
   Wait for network and fonts (`await page.waitForLoadState('networkidle')`, `await page.evaluate(() => document.fonts.ready)`) and capture:
   - Web: `01-desktop-default-1440x900.png` (`1440x900`) & `02-mobile-default-390x844.png` (`390x844`)
   - React Native (`rn-testing`): `01-mobile-default-390x844.png` (`390x844`) & `02-tablet-default-768x1024.png` (`768x1024`)
   - Plus `03-interactive-or-modal-state.png` and `04-empty-or-error-state.png`.
2. **Multimodal Inspection (Image-Capable Reader on `.png` files):**
   - **Tester (Phase 2)** inspects every `.png` against the **5-Point UI/UX Rubric**:
     1. **Layout & Safe Area:** Zero overlapping text, clipped buttons, or notch/edge collision.
     2. **Responsive Adaptation:** Clean `390x844` mobile stacking and balanced `1440x900` (Web) or `768x1024` (Tablet) layout.
     3. **Typography, Contrast & Touch Targets:** Legible contrast, clean multi-script/diacritic glyphs, `>= 44x44px` mobile hitboxes.
     4. **Zero Raw Data Leaks:** No visible `undefined`, `null`, `NaN`, `[object Object]`, or raw i18n keys.
     5. **Visual Polish & Minimalism:** Consistent spacing/radii, zero unrequested UI bloat.
   - **Reviewer Optimization (Token Saver):** If Tester Phase 2 already marked all screenshots `[PASS]` with detailed vision findings, Reviewer only spot-checks the primary mobile/desktop screenshot (`01-*`, `02-*`) unless the git diff suggests a visual discrepancy.
   - **Never penalize a React Native mobile/tablet app for stretched layouts on Desktop (`1440x900`) or missing `npm run build`.**
